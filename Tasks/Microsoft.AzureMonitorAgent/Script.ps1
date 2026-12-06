param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://go.microsoft.com/fwlink/?linkid=2192409'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
