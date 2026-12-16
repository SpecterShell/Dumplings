param($Context)

$ExportWatchGuardDownloadPage = Get-DumplingsTaskExport -From '#WatchGuard' -Key 'WatchGuardDownloadPage'

$InstallerUrl = $ExportWatchGuardDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('WSM') } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
