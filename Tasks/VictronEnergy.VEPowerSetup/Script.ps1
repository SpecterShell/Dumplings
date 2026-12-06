param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://updates.victronenergy.com/feeds/ve-power-setup/windows/version.txt'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim().TrimEnd('_')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://updates.victronenergy.com/feeds/ve-power-setup/windows/VEPowerSetupInstaller.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
