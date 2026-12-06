param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.evolis.com/Badgy/windows/badgestudio.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromExe }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
