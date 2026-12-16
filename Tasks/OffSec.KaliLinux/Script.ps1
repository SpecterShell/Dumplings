param($Context)

$ExportWSLDistributions = Get-DumplingsTaskExport -From '#WSL' -Key 'WSLDistributions'

$Object1 = $ExportWSLDistributions.distributions.Where({ $_.PackageFamilyName -eq 'KaliLinux.54290C8133FEE_ey8k8hqnwqnmg' }, 'First')[0]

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
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
