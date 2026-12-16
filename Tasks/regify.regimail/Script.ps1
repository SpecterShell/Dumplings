param($Context)

$ExportRegifyClients = Get-DumplingsTaskExport -From '#regify' -Key 'RegifyClients'

$regifyClient = $ExportRegifyClients['regify_client']

# Version
$Context.CurrentState.Version = $regifyClient.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $regifyClient.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
