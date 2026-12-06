param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://storage.googleapis.com/nextdns_windows/info.json'

# Version
$Context.CurrentState.Version = $Object1.stable.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.stable.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
