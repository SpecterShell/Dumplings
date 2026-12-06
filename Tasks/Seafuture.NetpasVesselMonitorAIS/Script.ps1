param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://www.netpas.net/pageMove/download/NVM' -Method Get
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = {
    param($InstallerFile)
    $Version = $InstallerFile | Read-FileVersionFromExe
    @{ Version = $Version; RealVersion = $InstallerFile | Read-ProductVersionFromExe }
  }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
