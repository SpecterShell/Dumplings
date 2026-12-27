param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://waz.smartdraw.com/downloads/electron/SmartDrawSetup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.NSIS'; Read-ProductVersionFromNSIS -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
