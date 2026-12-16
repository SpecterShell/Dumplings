param($Context)

$ExportVisionAidDownloadPage = Get-DumplingsTaskExport -From '#VisionAid' -Key 'VisionAidDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportVisionAidDownloadPage.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'Ivona' -and $_.outerHTML -match 'Australian &amp; Welsh' } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
