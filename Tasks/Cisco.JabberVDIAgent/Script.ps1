param($Context)

$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.webex.com/downloads/jabber/jabber-vdi.html'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('CiscoJVDIAgent') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d{14})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
