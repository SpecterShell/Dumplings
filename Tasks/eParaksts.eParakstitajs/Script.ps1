param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.eparaksts.lv/files/ep3updates/eparakstitajs3-update-win64.xml'

# Version
$Context.CurrentState.Version = $Object1.update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://www.eparaksts.lv/files/ep3updates/eparakstitajs3-win32-$($Context.CurrentState.Version).msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.eparaksts.lv/files/ep3updates/eparakstitajs3-win64-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
