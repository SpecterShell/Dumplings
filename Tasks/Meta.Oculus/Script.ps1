param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.oculus.com/sparkle-updates/1582076955407037/'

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
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.pubDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = ($InstallerFile | Read-ProductVersionFromExe).Split('.')[0..2] -join '.'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -ForceSubmit:($TaskUpdate.ShouldMessage -and -not $TaskUpdate.ShouldSubmit)
