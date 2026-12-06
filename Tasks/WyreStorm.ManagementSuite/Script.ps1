param($Context)

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://www.wyrestorm.com/management-suite/' | Join-String -Separator "`n" | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//a[.//img/@src="https://www.wyrestorm.com/wp-content/uploads/2021/07/Download-Image.png"]').Attributes['href'].Value | ConvertTo-HtmlDecodedText
}

$Object2 = Get-WebResponseHeader -Uri $Context.CurrentState.Installer[0].InstallerUrl

# Version
$Context.CurrentState.Version = [regex]::Match(
  [System.Net.Http.Headers.ContentDispositionHeaderValue]::Parse($Object2.Headers.'Content-Disposition'[0]).FileName,
  '(\d+(?:\.\d+)+)'
).Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\') })
    $ZipFile.Dispose()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
