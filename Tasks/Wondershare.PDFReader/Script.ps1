param($Context)

$Context.CurrentState = $Global:DumplingsStorage.WondershareUpgradeInfo['13142']

# Installer
$Context.CurrentState.Installer = @(
  [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $Context.CurrentState.Installer[0].InstallerUrl.Replace('_64bit', '')
  }
  [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $Context.CurrentState.Installer[0].InstallerUrl
  }
)

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
