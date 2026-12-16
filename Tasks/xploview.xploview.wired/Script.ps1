param($Context)

$ExportxploviewPrefix = Get-DumplingsTaskExport -From '#xploview' -Key 'xploviewPrefix'
$ExportxploviewDownloadPage = Get-DumplingsTaskExport -From '#xploview' -Key 'xploviewDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportxploviewPrefix $ExportxploviewDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'xploview-setup' -and $_.href -notmatch 'wireless|legacy' } catch {} }, 'First')[0].href | ConvertTo-HtmlDecodedText
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
