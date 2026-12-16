param($Context)

$ExportWatchGuardDownloadPage = Get-DumplingsTaskExport -From '#WatchGuard' -Key 'WatchGuardDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportWatchGuardDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('WG-Authentication-Gateway') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
