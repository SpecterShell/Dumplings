param($Context)

$ExportSmartBearApps = Get-DumplingsTaskExport -From '#SmartBear' -Key 'SmartBearApps'

# Version
$Context.CurrentState.Version = $ExportSmartBearApps.customtableitem_org_ReReplacers[0].org_ReReplacer.Where({ $_.Search -eq '{{latest-readyapi-version-title-build}}' }, 'First')[0].Replace

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://dl.eviware.com/ready-api/$($Context.CurrentState.Version)/LoadUIAgent-x64-$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
