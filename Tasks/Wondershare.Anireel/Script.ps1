param($Context)

$ExportWondershareUpgradeInfo = Get-DumplingsTaskExport -From '#Wondershare' -Key 'WondershareUpgradeInfo'

$Context.CurrentState = $ExportWondershareUpgradeInfo['9589']

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
