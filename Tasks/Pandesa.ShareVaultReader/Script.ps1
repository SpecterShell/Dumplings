param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = 'https://www.sharevault.net/apps/ShareVaultReader.msi'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSI'; $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
