param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://clockassist.partners/api/v1/configurations/3fe96887-783a-4c08-a5d6-2ea02cfca262/windows'
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerUrl = $Object1.urls.installers.msi
# }

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://clockassist-downloads.s3.eu-central-1.amazonaws.com/partners/clockassist/installer/Setup.msi'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
