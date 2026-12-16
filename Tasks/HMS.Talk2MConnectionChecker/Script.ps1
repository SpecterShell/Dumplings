param($Context)

$ExportHMSDownloadPage = Get-DumplingsTaskExport -From '#HMS' -Key 'HMSDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportHMSDownloadPage.Links.Where({ try { $_.href.Contains('.msi') -and $_.href.Contains('talk2m-connection-checker') } catch {} }, 'First')[0].href | Split-Uri -LeftPart 'Path'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
