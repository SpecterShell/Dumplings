param($Context)

$Prefix = 'https://static.ampcode.com/cli/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}cli-version.txt"

# Version
$Context.CurrentState.Version = $Object1.Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/amp-windows-x64-baseline.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
