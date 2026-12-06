param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://perbank.cdn-static.abchina.com/POBNew/ext/PowerExtensionABC.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  LegacyState = @{ ValidatorField = 'ETag' }
  Method      = 'GET'
  UserAgent   = $WinGetUserAgent
  ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
