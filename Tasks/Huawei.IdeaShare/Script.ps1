param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$WebData = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.huaweicloud.com/product/ideahub/ideashare.html'
  $Data = Invoke-PlaywrightJavaScript -Page $Page -Expression '() => ({ Version: versionDict.windowVersion, InstallerUrl: windowsUrl })'
  $Data.Version = [regex]::Match($Data.Version, '(\d+(?:\.\d+)+)').Groups[1].Value
  $Data
}

# Version
$Context.CurrentState.Version = $WebData.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{ InstallerUrl = $WebData.InstallerUrl }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
