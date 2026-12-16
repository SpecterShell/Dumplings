param($Context)

$ExportSyncROSoftApps = Get-DumplingsTaskExport -From '#SyncROSoft' -Key 'SyncROSoftApps' | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $ExportSyncROSoftApps.checkVersion.builds.currentVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://archives.oxygenxml.com/Oxygen/Developer/InstData$($Context.CurrentState.Version)/Windows64/VM/oxygenDeveloper-64bit-openjdk.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $ExportSyncROSoftApps.GetElementsByTagName('build')[0].pubDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ExportSyncROSoftApps.GetElementsByTagName('build')[0].description | Where-Object -FilterScript { $_.platform -split ', ' -contains 'Windows' -and $_.product -split ', ' -contains 'Developer' } | Select-Object -ExpandProperty '#text' | Join-String -Separator "`n" | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://www.oxygenxml.com/xml_developer/whatisnew$($TaskUpdate.CandidateState.Version).html"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
