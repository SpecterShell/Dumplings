param($Context)

$ExportDMTDownloadPageUrl = Get-DumplingsTaskExport -From '#DMT' -Key 'DMTDownloadPageUrl'
$ExportDMTDownloadPage = Get-DumplingsTaskExport -From '#DMT' -Key 'DMTDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportDMTDownloadPageUrl ($ExportDMTDownloadPage.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('dmtdeviceenabler') } catch {} }).href | Sort-Object -Property { [ChunkVersion][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1)
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
