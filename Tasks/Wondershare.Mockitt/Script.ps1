param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mockitt.com/api/v2/client/desktop/check_update.json' -Body @{
  region   = 'US'
  version  = $Context.Status.Contains('New') ? '6.0.0' : $Context.LastState.Version
  platform = 'win32'
  arch     = 'x64'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.wondershare.com/cbs_down/mockitt_full8040.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
