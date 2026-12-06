param($Context)

# x86
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrlX86 = Get-RedirectedUrl1st -Uri 'https://bff-pc.qishui.com/light/invoke/download?os=win32&arch=ia32' -Method GET
}
$VersionX86 = [regex]::Match($InstallerUrlX86, '/(\d+\.\d+\.\d+)/').Groups[1].Value

# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = Get-RedirectedUrl1st -Uri 'https://bff-pc.qishui.com/light/invoke/download?os=win32&arch=x64' -Method GET
}
$VersionX64 = [regex]::Match($InstallerUrlX64, '/(\d+\.\d+\.\d+)/').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
