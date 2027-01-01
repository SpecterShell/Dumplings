param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Invoke-PlaywrightFetch -Uri 'https://www.ravensoundsoftware.com/raven-pro-downloads/' -Headless -Stealth -SolveCloudflare | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = $Object1.Where({ try { $_.href.Contains('.exe') -and $_.href -match 'RavenPro' -and $_.href -match 'windows' -and $_.href -match 'installer' } catch {} }, 'First')[0].href.Trim()
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'RavenPro-(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
