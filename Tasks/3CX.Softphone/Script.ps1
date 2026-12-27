param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads-global.3cx.com/downloads/3cxsoftphone/3CX.msix'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSIX'; $InstallerFile | Read-ProductVersionFromMSIX }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
