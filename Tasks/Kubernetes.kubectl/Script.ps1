param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://dl.k8s.io/release/stable.txt'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim() -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://dl.k8s.io/release/v$($Context.CurrentState.Version)/bin/windows/386/kubectl.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://dl.k8s.io/release/v$($Context.CurrentState.Version)/bin/windows/amd64/kubectl.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://dl.k8s.io/release/v$($Context.CurrentState.Version)/bin/windows/arm64/kubectl.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
