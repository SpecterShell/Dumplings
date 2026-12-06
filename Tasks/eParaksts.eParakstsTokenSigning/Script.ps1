param($Context)

$Prefix = 'https://www.eparaksts.lv/files/ep3/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}eparaksts-token-signing-windows.xml"

# Version
$Context.CurrentState.Version = $Object1.update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.update.uri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
