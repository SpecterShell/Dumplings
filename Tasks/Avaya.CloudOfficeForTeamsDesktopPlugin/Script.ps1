param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://support.avaya.com/public/index?page=content&id=ADMN116826'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href -match 'AvayaCloudOfficeForTeamsDesktopPlugin' } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
