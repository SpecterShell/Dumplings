param($Context)

$ExportPathwayDownloadPage = Get-DumplingsTaskExport -From '#Pathway' -Key 'PathwayDownloadPage'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportPathwayDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('FlexWhiteboard') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
