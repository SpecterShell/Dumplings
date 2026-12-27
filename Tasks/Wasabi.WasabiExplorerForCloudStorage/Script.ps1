param($Context)

# Installer
Import-DumplingsPlugin 'Browser.Playwright'
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Use-PlaywrightPage -Stealth -Headless {
    param($Page)
    $null = Open-PlaywrightPage -Page $Page -Uri 'https://docs.wasabi.com/docs/how-do-i-use-wasabi-explorer-for-windows-with-wasabi'
    Read-PlaywrightLocator -Page $Page -Selector 'xpath=//a[contains(@href, ".exe") and contains(@href, "WasabiExplorerSetup")]' -Property Attribute -AttributeName href
  }
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
