param($Context)

$ExportLocklizardApps = Get-DumplingsTaskExport -From '#Locklizard' -Key 'LocklizardApps'

if ($ExportLocklizardApps.Contains('PDCWriterS5')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Next major version available'
}

# Version
$Context.CurrentState.Version = $ExportLocklizardApps.PDCWriterS4.Vers

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportLocklizardApps.PDCWriterS4.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
