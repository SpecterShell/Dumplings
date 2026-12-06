param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://updates.victronenergy.com/feeds/VictronConnect/windows/w10/version.txt'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://updates.victronenergy.com/feeds/VictronConnect/windows/w10/VictronConnectInstaller.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
