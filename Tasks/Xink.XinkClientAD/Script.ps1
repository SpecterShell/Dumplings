param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.xink.io/win/clientad'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'Hash'
  LegacyState   = @{ InstallerIndex = 0 }
  AllowRollback = $true
  ReadVersion   = { param($Path) $Path | Read-ProductVersionFromMsi }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
