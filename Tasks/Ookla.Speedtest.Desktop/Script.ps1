param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.speedtest.net/apps/windows' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('//span[@class="u-note"]').InnerText, 'v(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = "https://install.speedtest.net/app/windows/$($Context.CurrentState.Version)/speedtestbyookla_x86.msi"
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://install.speedtest.net/app/windows/$($Context.CurrentState.Version)/speedtestbyookla_x64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
