param($Context)

$Object1 = Invoke-WebRequest -Uri 'http://www.360.cn/desktop/'
# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('360DesktopLite') } catch {} }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) ($Path | Read-ProductVersionRawFromExe).ToString() }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
