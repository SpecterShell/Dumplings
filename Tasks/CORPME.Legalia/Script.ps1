param($Context)

$InstallerUrl = 'https://www.registradores.org/legaliaversiones/Legalia2Setup.msi'

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'msi'
  InstallerUrl  = $InstallerUrl
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromMsi }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
