param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$DownloadUrl = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.thebrain.com/download'
  Read-PlaywrightLocator -Page $Page -Selector 'xpath=//a[contains(.//span, "Download")]' -Property Attribute -AttributeName href
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $DownloadUrl -TimeoutSec 30 | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
