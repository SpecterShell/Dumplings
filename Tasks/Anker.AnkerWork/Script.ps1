param($Context)

$Prefix = 'https://us.ankerwork.com/pages/download-software'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri $Prefix
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'AnkerWork' -and $_.href -match 'Setup' -and $_.href.Contains('ia32') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
