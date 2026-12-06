param($Context)

# Version
$Context.CurrentState.Version = $Global:DumplingsStorage.LocklizardApps.PDCViewer.Vers

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.LocklizardApps.PDCViewer.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
