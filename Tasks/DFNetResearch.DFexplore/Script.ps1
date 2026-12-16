param($Context)

$ExportDFNetResearchDownloadPage = Get-DumplingsTaskExport -From '#DFNetResearch' -Key 'DFNetResearchDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportDFNetResearchDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href -match 'DFexplore' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
