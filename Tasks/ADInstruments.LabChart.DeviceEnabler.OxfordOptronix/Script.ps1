param($Context)

$ExportADInstrumentsApps8 = Get-DumplingsTaskExport -From '#ADInstruments' -Key 'ADInstrumentsApps8'

$Prefix = 'https://cdn.adinstruments.com/'

$Object1 = $ExportADInstrumentsApps8.Where({ $_.ID -eq 'OxfordOptronix' }, 'First')[0]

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
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.'Release Date' | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  $TaskUpdate.CandidateState.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
  Register-DumplingsTaskIce -Context $Context -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion = $TaskUpdate.CandidateState.RealVersion
    SourceVersion = $TaskUpdate.CandidateState.Version
    PackageLocale = 'en-US'
  } -Lookup @{ Page = 'oxford-optronix-device-enabler' }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
