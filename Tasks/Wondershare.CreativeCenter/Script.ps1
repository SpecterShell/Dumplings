param($Context)

$Context.CurrentState = $Global:DumplingsStorage.WondershareUpgradeInfo['10819']

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
