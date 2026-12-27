param($Context)

$Object1 = Invoke-RestMethod -Uri "https://app-updates.agilebits.com/check/3/10.0.22000/x86_64/OPW8/en/$($Context.LastState.Contains('RawVersion') ? $Context.LastState.RawVersion: '81026039')/A1/N/msi"
# $Object1 = Invoke-RestMethod -Uri "https://app-updates.agilebits.com/check/3/10.0.22000/x86_64/OPW8/en/$($Context.LastState.Contains('RawVersion') ? $Context.LastState.RawVersion: '81026039')/A1/N/msix"

# Version
$Context.CurrentState.Version = $Object1.available -eq '0' ? $Context.LastState.Version: $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://c.1password.com/dist/1P/win8/1PasswordSetup-$($Context.CurrentState.Version).msi"
}
$Context.CurrentState.Installer += $InstallerMSIX = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = "https://c.1password.com/dist/1P/win8/1PasswordSetup-$($Context.CurrentState.Version).msixbundle"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = "https://c.1password.com/dist/1P/win8/1PasswordSetup-$($Context.CurrentState.Version).msixbundle"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$InstallerMSIX.InstallerUrl] = $InstallerMSIXFile = Get-TempFile -Uri $InstallerMSIX.InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSIX'
  $TaskUpdate.CandidateState.RealVersion = ($InstallerMSIXFile | Get-MSIXManifest | ConvertFrom-Xml).GetElementsByTagName('Package')[0].Version
  # RawVersion
  $RawVersion = $TaskUpdate.CandidateState.RealVersion.Split('.').ForEach({ [int]$_ })
  $TaskUpdate.CandidateState.RawVersion = '{0}{1}{2}{3:d3}' -f @($RawVersion)
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
