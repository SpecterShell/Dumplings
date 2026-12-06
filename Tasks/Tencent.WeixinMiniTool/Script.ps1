param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://devtools.wxqcloud.qq.com.cn/WechatWebDev/minitool/versions/history_minitool.js' | Get-EmbeddedJson -StartsFrom '(' | ConvertFrom-Json
$Object2 = $Object1.history[0]

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2.downloads.Where({ $_.os -eq 'Windows' -and $_.arch -eq '64' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
