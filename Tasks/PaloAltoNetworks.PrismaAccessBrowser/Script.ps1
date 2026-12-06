param($Context)

# x64
$Object1 = (Invoke-RestMethod -Uri 'https://releases.talon-sec.com/api/v1/appcast.xml?appid={dfef2477-4f0e-454b-bc0d-03ce61074e4c}&platform=win&architecture=x64&channel=packaged')[-1]
# arm64
$Object2 = (Invoke-RestMethod -Uri 'https://releases.talon-sec.com/api/v1/appcast.xml?appid={dfef2477-4f0e-454b-bc0d-03ce61074e4c}&platform=win&architecture=arm64&channel=packaged')[-1]

if ($Object1.enclosure.shortVersionString -ne $Object2.enclosure.shortVersionString) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object1.enclosure.shortVersionString), arm64: $($Object2.enclosure.shortVersionString)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.enclosure.shortVersionString

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.enclosure.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.enclosure.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.pubDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
