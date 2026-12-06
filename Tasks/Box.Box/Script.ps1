param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cdn07.boxcdn.net/Autoupdate6.json'

# Version
$Context.CurrentState.Version = $Object1.win.enterprise.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.win.enterprise.'download-url'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
