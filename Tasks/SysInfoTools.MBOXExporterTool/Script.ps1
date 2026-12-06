param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.sysinfotools.com/mbox-exporter.php' | ConvertFrom-Html
# Installer
# The page no longer carries the #download_link input; the download is a plain anchor now
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//a[contains(@href,".exe")]').Attributes['href'].Value
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromExe }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
