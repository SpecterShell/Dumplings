param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://downloads.factory.ai/factory-desktop/LATEST'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://downloads.factory.ai/factory-desktop/releases/$($Context.CurrentState.Version)/win32/x64/Factory-$($Context.CurrentState.Version) Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
