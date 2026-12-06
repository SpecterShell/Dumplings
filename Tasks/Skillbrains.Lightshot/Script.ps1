param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updater.prntscr.com/getver/lightshot'

# Version
$Context.CurrentState.Version = $Object1.update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.update.installerurl | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
