param($Context)

$ExportIgneusPrefix = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusPrefix'
$ExportIgneusDownloadPage = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportIgneusPrefix $ExportIgneusDownloadPage.Links.Where({ $_.href.EndsWith('.exe') -and $_.href -match 'Setup' -and $_.href -match 'SFC' }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
