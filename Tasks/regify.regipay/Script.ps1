param($Context)

$ExportRegifyClients = Get-DumplingsTaskExport -From '#regify' -Key 'RegifyClients'

$regipay = $ExportRegifyClients['regipay']

# Version
$Context.CurrentState.Version = $regipay.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $regipay.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.AKInstaller'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromAKInstaller
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
