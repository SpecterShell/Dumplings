param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://bim.dalux.com/Desktop/Dalux.appinstaller'

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'appx'
  InstallerUrl  = $Object1.AppInstaller.MainBundle.Uri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
