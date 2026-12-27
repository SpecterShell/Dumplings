param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://apps.docman.com/'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href -match 'Migration[^a-zA-Z]+Agent' -and $_.href.Contains('sco') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = { param($InstallerFile) Import-DumplingsPlugin 'Installer.MSI'; $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
