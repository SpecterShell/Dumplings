param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://chat.xiaoheihe.cn/chatroom/settings/get_history_version?os_type=web&version=999.0.4&x_os_type=Windows&type=32&hkey=S2UYS97&_time=1&nonce=1'
$VersionX86 = $Object1.result.list[0].version
# x64
$Object2 = Invoke-RestMethod -Uri 'https://chat.xiaoheihe.cn/chatroom/settings/get_history_version?os_type=web&version=999.0.4&x_os_type=Windows&type=64&hkey=S2UYS97&_time=1&nonce=1'
$VersionX64 = $Object2.result.list[0].version

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.result.list[0].download_url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.result.list[0].download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.result.list[0].publish_time | ConvertFrom-UnixTimeSeconds

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.result.list[0].version_content | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
