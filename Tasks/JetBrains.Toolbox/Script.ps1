param($Context)

$ExportJetBrainsApps = Get-DumplingsTaskExport -From '#JetBrains' -Key 'JetBrainsApps'

$Object1 = $ExportJetBrainsApps.TBA.release

# Version
$Context.CurrentState.Version = $Object1.build

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.downloads.windows.link
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.downloads.windowsARM64.link
}

Register-DumplingsInstallerVerification -Context $Context -InstallerUrl $Object1.downloads.windows.link -ChecksumUrl $Object1.downloads.windows.checksumLink
Register-DumplingsInstallerVerification -Context $Context -InstallerUrl $Object1.downloads.windowsARM64.link -ChecksumUrl $Object1.downloads.windowsARM64.checksumLink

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

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.notesLink
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-FileVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
