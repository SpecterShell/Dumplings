param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://autoupdate.mbconnectline.com/api?app=anybusdefendermanager'

# Version
$Context.CurrentState.Version = $Object1.newappversion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.dl_path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
