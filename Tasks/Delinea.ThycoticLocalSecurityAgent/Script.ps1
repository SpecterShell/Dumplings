param($Context)

$ExportDelineaDownloadPage = Get-DumplingsTaskExport -From '#Delinea' -Key 'DelineaDownloadPage' | ConvertFrom-Html

# x64
$Object1 = $ExportDelineaDownloadPage.SelectSingleNode('//tr[contains(./td[2], "Local Security Solution Agent (x64)")]')
$VersionX64 = [regex]::Match($Object1.SelectSingleNode('./td[1]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value
# arm64
$Object2 = $ExportDelineaDownloadPage.SelectSingleNode('//tr[contains(./td[2], "Local Security Solution Agent (ARM64)")]')
$VersionARM64 = [regex]::Match($Object2.SelectSingleNode('./td[1]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: ${VersionARM64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.SelectSingleNode('./td[2]//a').Attributes['href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.SelectSingleNode('./td[2]//a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
