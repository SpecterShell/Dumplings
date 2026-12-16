param($Context)

$ExportLocklizardApps = Get-DumplingsTaskExport -From '#Locklizard' -Key 'LocklizardApps'

if ($ExportLocklizardApps.Contains('PDCWriter6')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Next major version available'
}

# Version
$Context.CurrentState.Version = $ExportLocklizardApps.PDCWriter5.Vers

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportLocklizardApps.PDCWriter5.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
