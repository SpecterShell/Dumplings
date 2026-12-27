param($Context)

$ExportPWPWDownloadPagePrefix = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPagePrefix'
$ExportPWPWDownloadPage = Get-DumplingsTaskExport -From '#PWPW' -Key 'PWPWDownloadPage'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportPWPWDownloadPagePrefix $ExportPWPWDownloadPage.Links.Where({ try { $_.href -match 'Sigillumcardconnectorinstaller\.msi$' } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSI'; $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
