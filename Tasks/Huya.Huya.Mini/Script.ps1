param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.huya.com/huyapc/install/HuyaMiniClient.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'x-oss-hash-crc64ecma'
  ReadVersion    = {
    param($Path)
    $Version = Read-FileVersionRawFromExe -Path $Path
    if ($null -ne $Version) { $Version.ToString() }
  }
  LegacyBaseline = @(
    @{
      Validator  = 'Header'
      HeaderName = 'x-oss-hash-crc64ecma'
      Values     = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
