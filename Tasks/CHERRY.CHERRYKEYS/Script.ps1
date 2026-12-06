param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.cherry.de/en-us/products/software-services/cherry-keys' -Headers @{ 'Accept-Language' = 'en-US' }

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrlX86 = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('x86') } catch {} }, 'First')[0].href
}
$VersionX86 = [regex]::Match($InstallerUrlX86, 'x86_(\d+_\d+_\d+)').Groups[1].Value.Replace('_', '.')

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('x64') } catch {} }, 'First')[0].href
}
$VersionX64 = [regex]::Match($InstallerUrlX64, 'x64_(\d+_\d+_\d+)').Groups[1].Value.Replace('_', '.')

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
