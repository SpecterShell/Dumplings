param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://tandemhealth.blob.core.windows.net/tandem-public/launchable-native/Tandem%20Installer.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
