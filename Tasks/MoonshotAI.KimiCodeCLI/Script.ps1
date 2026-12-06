param($Context)

$Prefix = 'https://code.kimi.com/kimi-code/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}latest" | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim()

$Prefix += "binaries/$($Context.CurrentState.Version)/"
$Object2 = Invoke-RestMethod -Uri "${Prefix}manifest.json"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object2.platforms.'win32-x64'.filename
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Prefix $Object2.platforms.'win32-arm64'.filename
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
