param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://bim.dalux.com/desktop/DaluxDesktop.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
