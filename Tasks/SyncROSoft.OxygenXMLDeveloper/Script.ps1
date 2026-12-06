param($Context)

# Version
$Context.CurrentState.Version = $Global:DumplingsStorage.SyncROSoftApps.checkVersion.builds.currentVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://archives.oxygenxml.com/Oxygen/Developer/InstData$($Context.CurrentState.Version)/Windows64/VM/oxygenDeveloper-64bit-openjdk.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Global:DumplingsStorage.SyncROSoftApps.GetElementsByTagName('build')[0].pubDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Global:DumplingsStorage.SyncROSoftApps.GetElementsByTagName('build')[0].description | Where-Object -FilterScript { $_.platform -split ', ' -contains 'Windows' -and $_.product -split ', ' -contains 'Developer' } | Select-Object -ExpandProperty '#text' | Join-String -Separator "`n" | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://www.oxygenxml.com/xml_developer/whatisnew$($Context.CurrentState.Version).html"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
