param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://delivery.anywhere365.io/deployment/msteams/Anywhere365IntegratorSetup.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
