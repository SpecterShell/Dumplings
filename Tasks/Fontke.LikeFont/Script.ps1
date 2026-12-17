param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://desk.likefont.com/client/update' -UserAgent 'likefont/0'

# Version
$Context.CurrentState.Version = $Object1.desktop.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.likefont.com/download/windows/LikeFont.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
