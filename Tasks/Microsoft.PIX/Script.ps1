param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://devblogs.microsoft.com/pix/download/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Latest main version\W+(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.Contains('.exe') -and $_.href.Contains('x64') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.Contains('.exe') -and $_.href.Contains('ARM64') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://devblogs.microsoft.com/pix/feed/').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = $Object2[0].link
      }

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.SelectSingleNode("//div[contains(@class, 'entry-content')]") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
