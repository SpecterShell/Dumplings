param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://omnitruck.chef.io/stable/chef/metadata/?p=windows&pv=10.0.22000&v=latest&m=x86_64&prerelease=false&nightlies=false' -Headers @{
  Accept = 'application/json'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.url, '(\d+(?:\.\d+)+-\d+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesRaw = Invoke-RestMethod -Uri "https://packages.chef.io/release-notes/chef/$($Object1.version).md" | Convert-MarkdownToHtml | Get-TextContent
    if ($ReleaseNotesRaw -match 'Release date: ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesRaw -replace 'Release date: ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})' | Format-Text
      }
    } elseif ($ReleaseNotesRaw -match '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesRaw | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesRaw | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
