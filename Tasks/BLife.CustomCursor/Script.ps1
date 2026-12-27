param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://custom-cursor.com/products/custom-cursor-for-windows'
  $null = Invoke-PlaywrightCloudflareChallenge -Page $Page
  Read-PlaywrightLocator -Page $Page -Selector 'a[href$=".exe"]' -Property Attribute -AttributeName href
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
