param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Invoke-PlaywrightFetch -Uri 'https://www.sdcard.org/downloads/formatter/' -Headless -Stealth -SolveCloudflare

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'SD Memory Card Formatter\s+(\d+(?:\.\d+)+)').Groups[1].Value

$Object2 = Invoke-PlaywrightFetch -Uri 'https://www.sdcard.org/downloads/formatter/sd-memory-card-formatter-for-windows-download/' -Headless -Stealth -SolveCloudflare | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "SDCardFormatterv5_WinEN/SD Card Formatter $($Context.CurrentState.Version) Setup EN.exe" }
  )
  InstallerUrl         = Join-Uri 'https://www.sdcard.org/downloads/formatter/sd-memory-card-formatter-for-windows-download/' $Object2.Where({ try { $_.href -match 'SDCardFormatterv5.+\.zip' } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
