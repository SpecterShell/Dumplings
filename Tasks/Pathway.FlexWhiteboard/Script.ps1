param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.PathwayDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('FlexWhiteboard') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
