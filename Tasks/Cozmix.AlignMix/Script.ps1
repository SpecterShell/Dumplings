param($Context)

$Prefix = 'https://www.alignmix.com/pro-download/'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ $_.href.EndsWith('.msi') }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSI'; $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
