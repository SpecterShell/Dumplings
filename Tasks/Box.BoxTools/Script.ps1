param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://e3.boxcdn.net/box-installers/boxedit/win/currentrelease/BoxToolsInstaller-AdminInstall.msi'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSI'; $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
