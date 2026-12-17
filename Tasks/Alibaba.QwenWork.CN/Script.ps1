param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://assets.qwenwork.cn/release/latest/qwenworkcn-setup-x64.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'x-oss-hash-crc64ecma'
  ReadVersion    = { param($Path) Read-ProductVersionFromExe -Path $Path }
  LegacyBaseline = @(
    @{
      Architecture = 'x64'
      Validator    = 'Header'
      HeaderName   = 'x-oss-hash-crc64ecma'
      Values       = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
