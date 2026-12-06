param($Context)

# Global
$Object1 = Invoke-RestMethod -Uri 'https://www.scholaread.com/api/configs/version'
# China
$Object2 = Invoke-RestMethod -Uri 'https://www.scholaread.cn/api/configs/version'

if ($Object1.data.pc.the_latest_version -ne $Object2.data.pc_cn.the_latest_version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Global: $($Object1.data.pc.the_latest_version), China: $($Object2.data.pc_cn.the_latest_version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.pc.the_latest_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.data.pc.feed_url "Scholaread-win-x64-$($Object1.data.pc.the_latest_version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = Join-Uri $Object2.data.pc_cn.feed_url "Scholaread-win-x64-$($Object2.data.pc_cn.the_latest_version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.pc.version_info_lang.en | ConvertFrom-Html | Get-TextContent | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.data.pc_cn.version_info_lang.zh | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
