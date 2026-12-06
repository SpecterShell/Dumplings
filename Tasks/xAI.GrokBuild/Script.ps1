param($Context)

$Prefix = 'https://x.ai/cli/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}stable" | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}grok-$($Context.CurrentState.Version)-windows-x86_64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "${Prefix}grok-$($Context.CurrentState.Version)-windows-aarch64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
