param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.HMSDownloadPage.Links.Where({ try { $_.href.Contains('.msi') -and $_.href.Contains('talk2m-connection-checker') } catch {} }, 'First')[0].href | Split-Uri -LeftPart 'Path'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
