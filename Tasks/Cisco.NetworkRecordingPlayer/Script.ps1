param($Context)

$ExportCiscoDownloadPage = Get-DumplingsTaskExport -From '#Cisco' -Key 'CiscoDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportCiscoDownloadPage.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('nbr2player') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2}-\d+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
