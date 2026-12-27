param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://boardmix.cn/download/'
  Invoke-PlaywrightJavaScript -Page $Page -Expression '() => ossMap'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.win10 | ConvertFrom-Base64
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
