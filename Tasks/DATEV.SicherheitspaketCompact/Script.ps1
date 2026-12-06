param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.datev.de/download/sipacompact/sipacompact.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromExe -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
