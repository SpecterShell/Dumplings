param($Context)

# Version
$Context.CurrentState.Version = (Invoke-WebRequest -Uri 'https://filoapp.dev/download/Filo-Setup-x64.exe.version' | Read-ResponseContent).Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://filoapp.dev/download/Filo-Setup-x64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
