param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://pc.weixin.qq.com/' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//a[@id="downloadButton"]').Attributes['href'].Value
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromNSIS }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
