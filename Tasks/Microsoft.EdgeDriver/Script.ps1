param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://msedgedriver.microsoft.com/LATEST_STABLE' | Read-ResponseContent).Trim()

# Version
$Context.CurrentState.Version = $Object1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://msedgedriver.microsoft.com/$($Context.CurrentState.Version)/edgedriver_win32.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://msedgedriver.microsoft.com/$($Context.CurrentState.Version)/edgedriver_win64.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://msedgedriver.microsoft.com/$($Context.CurrentState.Version)/edgedriver_arm64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
