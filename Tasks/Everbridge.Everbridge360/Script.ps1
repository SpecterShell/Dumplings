param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.everbridge.net/files/windows/everbridge360.appinstaller'

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = 'https://download.everbridge.net/files/windows/Everbridge360.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = 'https://download.everbridge.net/files/windows/Everbridge360.msix'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
