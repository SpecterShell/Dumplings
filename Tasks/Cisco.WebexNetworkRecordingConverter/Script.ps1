param($Context)

$ExportCiscoDownloadPage = Get-DumplingsTaskExport -From '#Cisco' -Key 'CiscoDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportCiscoDownloadPage.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('NBRConverter') } catch {} }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; $Path | Read-ProductVersionFromMsi }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
