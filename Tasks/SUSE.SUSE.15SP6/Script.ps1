param($Context)

$ExportWSLDistributions = Get-DumplingsTaskExport -From '#WSL' -Key 'WSLDistributions'

$Object1 = $ExportWSLDistributions.distributions.Where({ $_.PackageFamilyName -eq '46932SUSE.SUSELinuxEnterprise15SP6_022rs5jcyhyac' }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Amd64PackageUrl
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'arm64'
#   InstallerUrl = $Object1.Arm64PackageUrl
# }

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d{6})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSIX'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMSIX
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
