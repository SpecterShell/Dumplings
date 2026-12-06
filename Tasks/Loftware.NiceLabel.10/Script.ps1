param($Context)

$Prefix = 'https://www.loftware.com/customer-center/downloads/nicelabel-download-for-existing-customers'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.SelectSingleNode('//option[contains(text(), "NiceLabel 10.")]').Attributes['value'].Value
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-FileVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
