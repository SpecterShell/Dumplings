param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://qcad.org/qcad_downloads.php'

# Version
$Context.CurrentState.Version = $Object1.versions[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.downloads.($Context.CurrentState.Version).qcad.Where({ $_.os -eq 'windows' -and $_.cpu -eq 'win64' -and $_.ext -eq 'msi' }, 'First')[0].url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://qcad.org/en/changelog/#v$($Update.CandidateState.Version)"
    }

    $Object2 = Invoke-WebRequest -Uri 'https://qcad.org/en/changelog/' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[@id='v$($Update.CandidateState.Version)']")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(20\d{2}/\d{1,2}/\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::*') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
