param($Context)

$InstallerX64Url = Get-RedirectedUrl -Uri 'https://wireframesketcher.com/downloads/WireframeSketcher-latest-windows.exe'
$InstallerArm64Url = Get-RedirectedUrl -Uri 'https://wireframesketcher.com/downloads/WireframeSketcher-latest-windows.arm64.exe'

$MatchX64 = [regex]::Match($InstallerX64Url, 'WireframeSketcher-(\d+(?:\.\d+)+)\.exe$')
if (-not $MatchX64.Success) {
  throw "Could not parse version from x64 installer URL: $InstallerX64Url"
}
$MatchArm64 = [regex]::Match($InstallerArm64Url, 'WireframeSketcher-(\d+(?:\.\d+)+)\.arm64\.exe$')
if (-not $MatchArm64.Success) {
  throw "Could not parse version from arm64 installer URL: $InstallerArm64Url"
}

$VersionX64 = $MatchX64.Groups[1].Value
$VersionArm64 = $MatchArm64.Groups[1].Value
if ($VersionX64 -cne $VersionArm64) {
  throw "Inconsistent versions: x64 ($VersionX64) != arm64 ($VersionArm64)"
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerX64Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerArm64Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
