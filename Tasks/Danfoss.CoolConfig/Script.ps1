param($Context)

$Object1 = curl -fSsLA $DumplingsInternetExplorerUserAgent 'https://www.danfoss.com/en-us/service-and-support/downloads/dcs/coolconfig/' | Join-String -Separator "`n" | Get-EmbeddedLinks

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href | ConvertTo-Https
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
