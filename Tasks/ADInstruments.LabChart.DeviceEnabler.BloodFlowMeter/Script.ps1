param($Context)

$Prefix = 'https://cdn.adinstruments.com/'

$Object1 = $Global:DumplingsStorage.ADInstrumentsApps.Where({ $_.ID -eq 'Blood FlowMeter' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.DownloadURL
  Dependencies = [ordered]@{
    PackageDependencies = @(
      [ordered]@{
        PackageIdentifier = 'ADInstruments.LabChart'
        MinimumVersion    = $Object1.ChartVersion.ToString()
      }
    )
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.'Release Date' | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  $Context.CurrentState.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
  Register-DumplingsTaskIce -Context $Context -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion = $Context.CurrentState.RealVersion
    SourceVersion = $Context.CurrentState.Version
    PackageLocale = 'en-US'
  } -Lookup @{ Page = 'blood-flowmeter-device-enabler' }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
