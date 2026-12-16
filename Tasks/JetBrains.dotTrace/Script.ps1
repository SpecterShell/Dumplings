param($Context)

$ExportJetBrainsApps = Get-DumplingsTaskExport -From '#JetBrains' -Key 'JetBrainsApps'

$Object1 = $ExportJetBrainsApps.DP.release

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += $Installer = [ordered]@{
  InstallerUrl = $Object1.downloads.windowsWeb.link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'

    if ($Object1.whatsnew) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.whatsnew | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.notesLink
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # InstallerSha256
  $Installer['InstallerSha256'] = (Invoke-RestMethod -Uri $Object1.downloads.windowsWeb.checksumLink).Split()[0].ToUpper()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
