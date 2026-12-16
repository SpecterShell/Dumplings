param($Context)

$ExportIgneusPrefix = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusPrefix'
$ExportIgneusDownloadPage = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportIgneusPrefix $ExportIgneusDownloadPage.Links.Where({ $_.href.EndsWith('.exe') -and $_.href -match 'Flow.Test' }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromNsis }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
