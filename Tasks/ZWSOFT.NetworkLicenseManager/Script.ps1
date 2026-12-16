param($Context)

$ExportZWSOFTApps = Get-DumplingsTaskExport -From '#ZWSOFT' -Key 'ZWSOFTApps'

$Object1 = $ExportZWSOFTApps.data.Where({ $_.title -eq '网络服务套件' }, 'First')[0]
# $Object2 = Invoke-WebRequest -Uri $Object1.download.Where({ $_.name.Contains('32位') }, 'First')[0].url
$Object3 = Invoke-WebRequest -Uri $Object1.download.Where({ $_.name.Contains('64位') }, 'First')[0].url

# Installer
# $Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = Join-Uri 'https://upgrade-online.zwsoft.cn' ([regex]::Match($Object2.Content, 'https://download\.zwsoft\.cn/\d+/[a-zA-Z0-9]+([^"]+)').Groups[1].Value)
# }
# $VersionX86 = [regex]::Match($InstallerX86.InstallerUrl, '_(\d+(?:\.\d+)+)[_.]').Groups[1].Value

$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri 'https://upgrade-online.zwsoft.cn' ([regex]::Match($Object3.Content, 'https://download\.zwsoft\.cn/\d+/[a-zA-Z0-9]+([^"]+)').Groups[1].Value)
}
$VersionX64 = [regex]::Match($InstallerX64.InstallerUrl, '_(\d+(?:\.\d+)+)[_.]').Groups[1].Value

# if ($VersionX86 -ne $VersionX64) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.updateDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
