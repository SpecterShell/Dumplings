param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://store.activedirectorypro.com/downloads/365ProToolkit.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.AdvancedInstaller'; (Get-AdvancedInstallerMsiInfo -Path $Path -Name '365 Pro Toolkit.msi').DisplayVersion }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
