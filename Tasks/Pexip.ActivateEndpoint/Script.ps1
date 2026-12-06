param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.vmr.vc/public/software/endpoint-activation-desktop/latest/endpoint-activation-desktop-x64.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
