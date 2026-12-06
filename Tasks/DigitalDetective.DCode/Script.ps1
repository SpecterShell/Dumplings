param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.digital-detective.net/dcode/'

# The in-app manual update check fetches https://www.digital-detective.net/scripts/DCode.txt
# (captured in VM via Fiddler). That feed advertises 5.6.24123.1 (2024-05-02) and still
# points to the same downcode URL that now serves 5.7.26188.46, so the feed is stale and
# must not be used as the version source. The download page is authoritative.

$InstallerUrl = $Object1.Links.Where({ try { $_.href -match 'download\.php\?downcode=' -and $_.OuterHTML -match 'Download DCode™' } catch {} }, 'First')[0].href

$Object2 = Invoke-WebRequest -Uri $InstallerUrl -Method Head

# Version
$Context.CurrentState.Version = [regex]::Match(
  [System.Net.Http.Headers.ContentDispositionHeaderValue]::Parse($Object2.Headers.'Content-Disposition'[0]).FileName,
  '(\d+(?:\.\d+)+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType       = 'zip'
  NestedInstallerType = 'inno'
  InstallerUrl        = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
  $Context.CurrentState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.Name.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\') })
  $ZipFile.Dispose()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
