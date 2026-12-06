param($Context)

$Prefix = 'https://www.sillanumsoft.org/en/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'setup' } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
