param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://downloads.mariadb.org/rest-api/mariadb/all-releases/'

# Version
$Context.CurrentState.Version = $Version = $Object1.releases.Where({ $_.status -eq 'stable' }, 'First')[0].release_number

$Object2 = (Invoke-RestMethod -Uri "https://downloads.mariadb.org/rest-api/mariadb/${Version}/?os=Windows&cpu=x86_64").release_data.$Version
# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.files.Where({ $_.package_type -eq 'MSI Package' }, 'First')[0].file_download_url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.date_of_release | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
