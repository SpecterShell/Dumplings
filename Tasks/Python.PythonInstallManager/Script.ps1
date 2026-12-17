param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.python.org/ftp/python/pymanager/pymanager.appinstaller'

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.MainPackage.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = $Object1.AppInstaller.MainPackage.Uri
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Object1.AppInstaller.MainPackage.Uri -replace '\.msix$', '.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
