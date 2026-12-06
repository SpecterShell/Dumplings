param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://devtools.wxqcloud.qq.com.cn/WechatWebDev/nightly/versions/config.json').channels.Where({ $_.id -eq 'stable' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = (Get-RedirectedUrl -Uri $Object1.downloads.Where({ $_.os -eq 'Windows' -and $_.arch -eq '32' }, 'First')[0].url).Replace('dldir1.qq.com', 'dldir1v6.qq.com')
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = (Get-RedirectedUrl -Uri $Object1.downloads.Where({ $_.os -eq 'Windows' -and $_.arch -eq '64' }, 'First')[0].url).Replace('dldir1.qq.com', 'dldir1v6.qq.com')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://developers.weixin.qq.com/miniprogram/dev/devtools/log.html'
    }

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.description_en | Format-Text
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
