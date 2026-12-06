param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.defenderui.com/download/duiversion.txt'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.defenderui.com/Download/InstallDefenderUI.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
