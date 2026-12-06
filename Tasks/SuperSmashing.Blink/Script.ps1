param($Context)

$Prefix = 'https://www.joinblink.com/download'
$Object1 = Invoke-PlaywrightFetch -Uri $Prefix -Headless -Stealth -SolveCloudflare | Get-EmbeddedLinks

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'Blink' } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
