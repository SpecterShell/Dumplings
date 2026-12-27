param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.xink.io/win/clientad'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'Hash'
  AllowRollback = $true
  ReadVersion   = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; $Path | Read-ProductVersionFromMsi }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
