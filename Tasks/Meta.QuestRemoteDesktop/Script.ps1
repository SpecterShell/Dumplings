param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.oculus.com/sparkle-updates/6302841139769320/'

# Version
$Context.CurrentState.Version = $Object1.enclosure.version

# Installer
$InstallerUrlBuilder = [System.UriBuilder]::new($Object1.enclosure.url)
$InstallerUrlBuilder.Host = 'securecdn.oculus.com'
$InstallerUrlBuilder.Query = $InstallerUrlBuilder.Query -replace '&?fcl=[^&]+'
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrlBuilder.ToString().Replace(':443', '')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pubDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
