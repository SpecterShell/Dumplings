param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://teamwork-graph.atlassian.com/cli/twg-windows-x64.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://teamwork-graph.atlassian.com/cli/twg-windows-arm64.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) Read-ProductVersionFromMsi -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
