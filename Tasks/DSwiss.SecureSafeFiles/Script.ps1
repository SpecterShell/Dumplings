param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Invoke-PlaywrightFetch -Uri 'https://securesafe.com/' -Headless -Stealth -SolveCloudflare | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.Contains('.exe') -and $_.href -match 'SecureSafe-Files' } catch {} }, 'First')[0].href | Split-Uri -LeftPart 'Path'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
