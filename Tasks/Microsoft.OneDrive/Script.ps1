param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://g.live.com/1rewlive5skydrive/OneDriveProductionV2' | Read-ResponseContent | ConvertFrom-Xml | Select-Xml -XPath '/root/update' | Sort-Object -Property { [int]$_.Node.throttle } -Bottom 1 | Select-Object -ExpandProperty 'Node'

# Version
$Context.CurrentState.Version = $Object1.currentversion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.binary.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.amd64binary.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.arm64binary.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
