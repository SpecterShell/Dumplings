param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = 'https://cdn.investintech.com/download/InstallAble2ExtractPro.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = 'https://cdn.investintech.com/download/InstallAble2ExtractPro.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromExe }
  # The MSI carries the full three-part version while the EXE carries the two-part one; align the MSI with the EXE
  Installers            = @(
    @{
      InstallerIndex = 0
      ReadVersion    = { param($Path) ($Path | Read-ProductVersionFromMsi) -replace '\.\d+$', '' }
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
