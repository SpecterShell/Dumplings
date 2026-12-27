param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Invoke-PlaywrightFetch -Uri 'https://www.zultys.com/zac-download/' -Headless -Stealth -SolveCloudflare

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = [regex]::Match($Object1.Content, 'https://.+?ZAC_x86.+?\.exe').Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl = [regex]::Match($Object1.Content, 'https://.+?ZAC_x64.+?\.exe').Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
