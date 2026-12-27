param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.ipu.dk/products/co2-cycles-application/' -WaitUntil 'NetworkIdle'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

$InstallerLink = $Object1.Where({ try { $_.href -match '\.crdownload$' } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = '{0}.{1}{2}' -f $Context.CurrentState.Version.Split('.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerLink.href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
