param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://config.teams.microsoft.com/config/v1/MicrosoftTeams/27_1.0.0.0?environment=prod&agents=TeamsBuilds').TeamsBuilds.BuildSettings.Desktop

if (@(@('windows', 'windows64', 'arm64') | Sort-Object -Property { $Object1.$_.latestVersion } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "Windows x86 version: $($Object1.windows.latestVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "Windows x64 version: $($Object1.windows64.latestVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "Windows arm64 version: $($Object1.arm64.latestVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.windows64.latestVersion

# Installer
$Prefix = 'https://statics.teams.cdn.office.net'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = "${Prefix}/production-windows/$($Object1.windows.latestVersion)/Teams_windows.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "${Prefix}/production-windows-x64/$($Object1.windows64.latestVersion)/Teams_windows_x64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'exe'
  InstallerUrl  = "${Prefix}/production-windows-arm64/$($Object1.arm64.latestVersion)/Teams_windows_arm64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = "${Prefix}/production-windows/$($Object1.windows.latestVersion)/Teams_windows.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "${Prefix}/production-windows-x64/$($Object1.windows64.latestVersion)/Teams_windows_x64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = "${Prefix}/production-windows-arm64/$($Object1.arm64.latestVersion)/Teams_windows_arm64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
