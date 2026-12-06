param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://norconsultdigital.no/produkter/isy-linker/'

$VersionX86 = [regex]::Match($Object1.Content, 'ISY Linker.+?v\. (\d+(?:\.\d+)+)').Groups[1].Value
# $VersionX64 = [regex]::Match($Object1.Content, 'ISY Linker 64bit.+?v\. (\d+(?:\.\d+)+)').Groups[1].Value

# if ($VersionX86 -ne $VersionX64) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
#   return
# }

# Version
$Context.CurrentState.Version = $VersionX86

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = ''
# }
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x64'
#   InstallerUrl = ''
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'This package requires manual submission. Get the installer from the website.'
  }
}
