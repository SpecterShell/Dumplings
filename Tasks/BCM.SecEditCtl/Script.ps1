param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://pbank.bankcomm.cn/personbank/download/SecEditCFCAforBoCom.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
