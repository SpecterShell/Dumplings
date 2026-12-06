param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://www.kdocs.cn/kdg/api/v1/configure?idList=appOfficial').data.appOfficial | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.kdesktopWinOfficial[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.kdesktopWinOfficial[0].url.Replace('//volcengine-kdocs-cache.wpscdn.cn/', '//qn.cache.wpscdn.cn/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
