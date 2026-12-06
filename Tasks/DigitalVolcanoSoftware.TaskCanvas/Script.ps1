param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.digitalvolcano.co.uk/download/TaskCanvas_setup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-FileVersionFromExe }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
