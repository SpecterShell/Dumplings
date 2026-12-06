param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://worksheetcrafter.com/de/downloads/testversion'
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ $_.outerHTML.Contains('Download Windows') }, 'First')[0].href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ContentLength'
  LegacyState   = @{ ValidatorField = 'ContentLength' }
  AllowRollback = $true
  ReadVersion   = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
