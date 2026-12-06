param($Context)

$Object1 = $Global:DumplingsStorage.WSLDistributions.distributions.Where({ $_.PackageFamilyName -eq '46932SUSE.openSUSETumbleweed_022rs5jcyhyac' }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Query        = [ordered]@{}
  Architecture = 'x64'
  InstallerUrl = $Object1.Amd64PackageUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d{6})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMSIX
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
