param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://download.snapform.com/redirect/sf_upgrade_1_6.php?os=exe' | Split-LineEndings
$VersionX86 = $Object1[0].Trim()
# x64
$Object2 = Invoke-RestMethod -Uri 'https://download.snapform.com/redirect/sf_upgrade_1_6.php?os=exe64' | Split-LineEndings
$VersionX64 = $Object2[0].Trim()

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1[1].Trim() | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2[1].Trim() | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
