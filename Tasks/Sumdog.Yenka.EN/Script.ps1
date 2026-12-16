param($Context)

$ExportYenkaDownloadPage = Get-DumplingsTaskExport -From '#Sumdog.Yenka' -Key 'YenkaDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $ExportYenkaDownloadPage.Links.Where({ try { $_.href -match 'yenka_(\d+(?:_\d+){3})(?!_de|_es)' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches[1].Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
