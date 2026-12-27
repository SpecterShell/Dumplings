param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://community.leap.com.au/s/downloads' -WaitUntil DOMContentLoaded
  $Page.Locator('a[href^="https://leaphome.sharepoint.com/"]:has-text("DOWNLOAD LEAP ENTERPRISE")').GetAttributeAsync('href').GetAwaiter().GetResult()
}

# Version
$Response = Invoke-WebRequest -Uri $InstallerUrl -Method Head -MaximumRedirection 0 -MaximumRetryCount 0 -SkipHttpErrorCheck -ErrorAction SilentlyContinue
if ($Response.Headers.Location[0].Split('?')[0] -notmatch '/(\d+(?:\.\d+){3})_LEAPEnterpriseX64Setup\.exe$') {
  throw 'Unexpected LEAP Enterprise installer redirect'
}
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
