param($Context)

$ExportWondershareUpgradeInfo = Get-DumplingsTaskExport -From '#Wondershare' -Key 'WondershareUpgradeInfo'

$Context.CurrentState = $ExportWondershareUpgradeInfo['7743']

$Context.CurrentState.Installer[0].AppsAndFeaturesEntries = @(
  [ordered]@{
    DisplayName = "Wondershare DemoCreator(Build $($Context.CurrentState.Version))"
    ProductCode = 'Wondershare DemoCreator_is1'
  }
  [ordered]@{
    DisplayName = "Wondershare DemoCreator Spark(Build $($Context.CurrentState.Version))"
    ProductCode = 'Wondershare DemoCreator Spark_is1'
  }
)

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
