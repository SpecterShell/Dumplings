param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.huya.com/huyapc/install/HuyaClientInstall.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'Header'
  HeaderName    = 'x-oss-hash-crc64ecma'
  Method        = 'HEAD'
  LegacyState   = @{ ValidatorField = 'Hash'; InstallerIndex = 0 }
  AllowRollback = $true
  ReadVersion   = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
