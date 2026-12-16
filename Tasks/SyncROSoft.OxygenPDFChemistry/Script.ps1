param($Context)

$ExportSyncROSoftApps = Get-DumplingsTaskExport -From '#SyncROSoft' -Key 'SyncROSoftApps' | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $ExportSyncROSoftApps.checkVersion.builds.currentVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://archives.oxygenxml.com/Oxygen/Chemistry/InstData$($Context.CurrentState.Version)/oxygen-pdf-chemistry.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $ExportSyncROSoftApps.GetElementsByTagName('build')[0].pubDate | Get-Date -AsUTC

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = "https://www.oxygenxml.com/pdf_chemistry/whatisnew$($TaskUpdate.CandidateState.Version).html"
    }

    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.SelectNodes('//div[@class="date"]/following-sibling::node()') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
