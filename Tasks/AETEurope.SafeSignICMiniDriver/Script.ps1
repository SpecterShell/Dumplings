param($Context)

$Prefix = 'https://www.uziregister.nl/uzi-pas/activeer-en-installeer-uw-uzi-pas/overzicht-safesign-software'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Link = Join-Uri $Prefix $Object1.Links.Where({ try { $_.outerHTML.Contains('Windows 64-bit') } catch {} }, 'First')[0].href
$Object2 = Invoke-WebRequest -Uri $Link -Method Head
if ($Object2.Headers.'Content-Type' -match 'text/html') {
  $Object2 = Invoke-WebRequest -Uri ($Prefix = $Link)
  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = Join-Uri $Prefix $Object2.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.outerHTML.Contains('Windows 64-bit') } catch {} }, 'First')[0].href
  }
} else {
  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = $Link
  }
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = @(
      [ordered]@{
        RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.msi') }, 'First')[0].FullName.Replace('/', '\')
      }
    )
    $ZipFile.Dispose()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
