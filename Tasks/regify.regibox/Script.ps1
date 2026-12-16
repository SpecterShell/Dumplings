param($Context)

$ExportRegifyClients = Get-DumplingsTaskExport -From '#regify' -Key 'RegifyClients'

$regibox = $ExportRegifyClients['regibox']

# Version
$Context.CurrentState.Version = $regibox.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $regibox.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
