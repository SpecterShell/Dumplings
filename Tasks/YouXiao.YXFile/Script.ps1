param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.yxfile.com.cn/data/downloads.json'

# Version
$Context.CurrentState.Version = $Object1.platforms.win.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.platforms.win.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
