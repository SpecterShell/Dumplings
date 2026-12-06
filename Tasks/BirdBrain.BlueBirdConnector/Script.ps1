param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://learn.birdbraintechnologies.com/downloads/installers/BlueBirdConnector.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
