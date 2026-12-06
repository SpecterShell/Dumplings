param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.airexplorer.net/downloads/AirExplorer-OnlineInstaller.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) (Read-ProductVersionRawFromExe -Path $Path).ToString(3) }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
