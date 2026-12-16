param($Context)

$ExportLocklizardApps = Get-DumplingsTaskExport -From '#Locklizard' -Key 'LocklizardApps'

# Version
$Context.CurrentState.Version = $ExportLocklizardApps.PDCViewer.Vers

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportLocklizardApps.PDCViewer.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
