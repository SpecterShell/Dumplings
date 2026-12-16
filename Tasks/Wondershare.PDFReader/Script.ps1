param($Context)

$ExportWondershareUpgradeInfo = Get-DumplingsTaskExport -From '#Wondershare' -Key 'WondershareUpgradeInfo'

$Context.CurrentState = $ExportWondershareUpgradeInfo['13142']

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
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
