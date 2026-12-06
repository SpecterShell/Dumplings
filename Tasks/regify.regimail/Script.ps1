param($Context)

$regifyClient = $Global:DumplingsStorage.RegifyClients['regify_client']

# Version
$Context.CurrentState.Version = $regifyClient.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $regifyClient.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
