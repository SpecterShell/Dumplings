param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://config.teams.microsoft.com/config/v1/MicrosoftTeams/49_1.0.0.0?environment=prod&agents=TeamsBuilds'

if (@(@('x86', 'x64', 'arm64') | Sort-Object -Property { $Object1.TeamsBuilds.BuildSettings.WebView2Canary.$_.latestVersion } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.TeamsBuilds.BuildSettings.WebView2Canary.x86.latestVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.TeamsBuilds.BuildSettings.WebView2Canary.x64.latestVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object1.TeamsBuilds.BuildSettings.WebView2Canary.arm64.latestVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.x64.latestVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'msix'
  InstallerUrl  = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.x86.buildLink
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.x64.buildLink
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.arm64.buildLink
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.x86.buildLink + '?p'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.x64.buildLink + '?p'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.TeamsBuilds.BuildSettings.WebView2Canary.arm64.buildLink + '?p'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
