param($Context)

$Object1 = $Global:DumplingsStorage.WSLDistributions.distributions.Where({ $_.StoreAppId -eq '9PDXGNCFSCZV' }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Amd64PackageUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.Arm64PackageUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d{6})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Context.CurrentState.Version, 'yyMMdd', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMSIX
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
