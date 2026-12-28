param($Context)

$Payload = (Invoke-RestMethod -Uri 'https://bsnv.app/releases/windows-x64/latest.json').payload | ConvertFrom-Base64 | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Payload.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://bsnv.app/releases/windows-x64/$($Payload.version)/Bossanova-Setup.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
