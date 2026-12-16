param($Context)

$ExportPWPWDownloadPagePrefix = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPagePrefix'
$ExportPWPWDownloadPage = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportPWPWDownloadPagePrefix $ExportPWPWDownloadPage.Links.Where({ try { $_.href -match 'Sigman_[\d.]+\.exe$' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
