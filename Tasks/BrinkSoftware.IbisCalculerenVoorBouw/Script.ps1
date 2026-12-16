param($Context)

$ExportBrinkSoftwareDownloadPage = Get-DumplingsTaskExport -From '#BrinkSoftware' -Key 'BrinkSoftwareDownloadPage'

$InstallerLink = $ExportBrinkSoftwareDownloadPage.Links.Where({ try { $_.href.Contains('.exe') -and $_.OuterHTML.Contains('Ibis Calculeren voor Bouw') -and $_.href.Contains('x64') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerLink.OuterHtml, '(\d+(?:\.\d+){2,})').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerLink.href | ConvertTo-UnescapedUri | Split-Uri -LeftPart Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
