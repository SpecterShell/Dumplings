param($Context)

if ($Global:DumplingsStorage.LocklizardApps.Contains('PDCWriter6')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Next major version available'
}

# Version
$Context.CurrentState.Version = $Global:DumplingsStorage.LocklizardApps.PDCWriter5.Vers

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.LocklizardApps.PDCWriter5.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
