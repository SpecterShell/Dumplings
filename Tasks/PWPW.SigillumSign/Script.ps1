param($Context)

$ExportPWPWDownloadPagePrefix = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPagePrefix'
$ExportPWPWDownloadPage = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPage'

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $ExportPWPWDownloadPagePrefix $ExportPWPWDownloadPage.Links.Where({ try { $_.href -match 'Sigillum_[\d.]+_x86\.msi$' } catch {} }, 'First')[0].href
}
$VersionX86 = [regex]::Match($InstallerX86.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $ExportPWPWDownloadPagePrefix $ExportPWPWDownloadPage.Links.Where({ try { $_.href -match 'Sigillum_[\d.]+_x64\.msi$' } catch {} }, 'First')[0].href
}
$VersionX64 = [regex]::Match($InstallerX64.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX86}, arm64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
