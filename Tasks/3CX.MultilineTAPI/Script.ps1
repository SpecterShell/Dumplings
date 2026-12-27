param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads-global.3cx.com/downloads/3CXTAPI18.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
