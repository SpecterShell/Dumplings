param($Context)

$Prefix = 'https://support.logmein.com/pro/help/pro-downloads-view-all'
$Object1 = Invoke-RestMethod -Uri 'https://support.logmein.com/api/i/pro/help/pro-downloads-view-all'
$Object2 = $Object1.components.Where({ $_.component -eq 'BrowseTree' }, 'First')[0].data.articleBody.content
$Object3 = $Object2 | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix ($Object3.Where({ try { ([uri]$_.href).AbsolutePath.EndsWith('/LogMeInClientApp.msi') } catch {} }, 'First')[0].href) | Split-Uri -LeftPart 'Path'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
