param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    # ReleaseNotesUrl (en-US)
    $CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.helpandmanual.com/news/'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://www.helpandmanual.com/news/feed/'

    $ReleaseNotesObject = $Object2.Where({ $_.title.Contains('SnipSVG') -and $_.title.Contains($CandidateState.Version -replace '(\.0+)+$') }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $CandidateState.ReleaseTime = $ReleaseNotesObject[0].pubDate | Get-Date -AsUTC
      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].encoded.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesObject[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.helpandmanual.com/download/snipsvg-setup.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
