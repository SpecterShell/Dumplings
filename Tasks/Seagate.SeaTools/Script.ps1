param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.seagate.com/content/dam/seagate/migrated-assets/www-content/support-content/downloads/seatools/_shared/downloads/SeaToolsWindowsInstaller.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.InstallBuilder'; Read-ProductVersionFromInstallBuilder -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
