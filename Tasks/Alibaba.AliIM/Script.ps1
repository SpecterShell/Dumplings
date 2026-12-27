param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://market.m.taobao.com/app/im/ww-home/index.html'
  $null = Wait-PlaywrightTask -Task ($Page.Locator('xpath=//span[@class="newVersion"]').First.HoverAsync())
  Read-PlaywrightLocator -Page $Page -Selector "xpath=//a[@class='windowVersions']" -Property Attribute -AttributeName href -State Visible
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '\((\d+\.\d+\.\d+[A-Za-z]*)\)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
