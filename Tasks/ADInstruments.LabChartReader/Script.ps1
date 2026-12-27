param($Context)

$MajorVersion = 8
if ((Invoke-WebRequest -Uri "https://www.adinstruments.com/LabChartReader$($MajorVersion + 1)SoftwareUpdateWin.plist" -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $MajorVersion += 1
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Next major version ${MajorVersion} available"
}
$Object1 = Invoke-RestMethod -Uri "https://www.adinstruments.com/LabChartReader${MajorVersion}SoftwareUpdateWin.plist" | ConvertFrom-PropertyList
$Object2 = $Object1.Where({ $_.ID -eq 'LabChartReader' -and $_.LanguageID -eq '5129' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://cdn.adinstruments.com/' $Object2.DownloadURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.'Release Date' | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
