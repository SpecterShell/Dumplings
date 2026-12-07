param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.helpandmanual.com/downloads.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.outerHTML -match 'H\+M Translation Assistant (\d+(?:\.\d+)+)' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches[1]

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.helpandmanual.com/news/'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://www.helpandmanual.com/news/feed/'

    $ReleaseNotesObject = $Object2.Where({ $_.title.Contains('Translation Assistant') -and $_.title.Contains($TaskUpdate.CandidateState.Version -replace '(\.0+)+$') }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ReleaseNotesObject[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].encoded.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesObject[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
