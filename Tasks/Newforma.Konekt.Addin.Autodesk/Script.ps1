param($Context)

$Object1 = Invoke-PlaywrightFetch -Uri 'https://www.newforma.com/app_market/autocad-plant-3d/autocad-plant-3d-newforma-konekt/' -Headless -Stealth -SolveCloudflare | Get-EmbeddedLinks

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
