param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.bento4.com/downloads/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('x86_64') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = '{0}.{1}.{2}-{3}' -f [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+)-(\d+)-(\d+)-(\d+)').Groups[1..4].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = $ZipFile.Entries.Where({ $_.FullName -match 'bin/[^/]+\.exe$' }).ForEach({
        [ordered]@{
          RelativeFilePath = $_.FullName.Replace('/', '\')
        }
      })
    $ZipFile.Dispose()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
