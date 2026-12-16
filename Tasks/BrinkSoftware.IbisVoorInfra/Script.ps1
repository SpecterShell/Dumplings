param($Context)

$ExportBrinkSoftwareDownloadPage = Get-DumplingsTaskExport -From '#BrinkSoftware' -Key 'BrinkSoftwareDownloadPage'

$InstallerLink = $ExportBrinkSoftwareDownloadPage.Links.Where({ try { $_.OuterHTML.Contains('Ibis voor Infra') -and $_.OuterHTML.Contains('setup') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerLink.OuterHtml, '(\d+(?:\.\d+){2,})').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerLink.href | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
