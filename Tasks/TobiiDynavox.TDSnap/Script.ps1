param($Context)

# The CDN pads the response with trailing whitespace, which breaks the XmlDocument conversion inside Get-AppInstallerInfo.
Import-DumplingsPlugin 'Installer.MSIX'
$Object1 = Get-AppInstallerInfo -Content ((Invoke-WebRequest -Uri 'https://download.mytobiidynavox.com/Snap/installers/td-distribute/Snap.WindowsUWP.OEM.appinstaller' | Read-ResponseContent).Trim())

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = $Object1.InstallerType
  InstallerUrl  = $Object1.InstallerUrl | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = $Object1.InstallerType
  InstallerUrl  = $Object1.InstallerUrl | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
