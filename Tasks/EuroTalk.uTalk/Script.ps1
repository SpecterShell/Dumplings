param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://s3.eu-west-1.amazonaws.com/live.cdn.utalk.com/Application/pc/updates.txt'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrlX86 = 'https://utalk.com/download?os_version=windows32'
}
$ResponseX86 = Invoke-WebRequest -Uri $InstallerUrlX86 -Method Head
$VersionX86 = [regex]::Match([System.Net.Http.Headers.ContentDispositionHeaderValue]::Parse($ResponseX86.Headers.'Content-Disposition'[0]).FileName, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrlX64 = 'https://utalk.com/download?os_version=windows64'
}
$ResponseX64 = Invoke-WebRequest -Uri $InstallerUrlX64 -Method Head
$VersionX64 = [regex]::Match([System.Net.Http.Headers.ContentDispositionHeaderValue]::Parse($ResponseX64.Headers.'Content-Disposition'[0]).FileName, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
