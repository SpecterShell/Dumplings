param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://updates.framer.com/electron/win32/x64/version-stable' | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://updates.framer.com/electron/win32/x64/Framer-$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
