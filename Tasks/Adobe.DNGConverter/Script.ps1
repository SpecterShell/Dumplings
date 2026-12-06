param($Context)

# Installer
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://www.adobe.com/go/dng_converter_win' -Method GET | ConvertTo-Https
}
$VersionX64 = [regex]::Match($InstallerX64.InstallerUrl, 'x64_(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$Context.CurrentState.Installer += $InstallerARM64 = [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://www.adobe.com/go/dng_converter_winarm' -Method GET | ConvertTo-Https
}
$VersionArm64 = [regex]::Match($InstallerARM64.InstallerUrl, 'arm64_(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

if ($VersionX64 -ne $VersionArm64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionArm64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
