param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.editplus.com/download.html' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = $Object1.SelectSingleNode('//*[@id="sub_64"]/a').Attributes['href'].Value
}
$VersionX64 = $InstallerUrlX64 -replace '.+epp(\d)(\d)\d*_0*(\d+).+', '$1.$2.$3.0'

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $InstallerUrlArm64 = $Object1.SelectSingleNode('//*[@id="sub_arm"]/a').Attributes['href'].Value
}
$VersionArm64 = $InstallerUrlArm64 -replace '.+epp(\d)(\d)\d*_0*(\d+).+', '$1.$2.$3.0'

if ($VersionX64 -ne $VersionArm64) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: ${VersionArm64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
