param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://tenzen.studio/api/v1/photon/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://downloads.tenzen.studio/photon/stable/win32/$($Context.CurrentState.Version)/Photon-Studio-$($Context.CurrentState.Version)-win-x64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://downloads.tenzen.studio/photon/stable/win32/$($Context.CurrentState.Version)/Photon-Studio-$($Context.CurrentState.Version)-win-arm64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
