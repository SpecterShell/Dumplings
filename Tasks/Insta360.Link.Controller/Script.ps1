param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://openapi.insta360.com/app/v1/common/upgrade/link_controller_win'

# Version
$Context.CurrentState.Version = '{1}.{2}' -f [regex]::Match($Object1.data.appVersion.version, '(\d+(?:\.\d+)+)_build(\d+)').Groups.Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.appVersion.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.appVersion.update_time | ConvertFrom-UnixTimeMilliseconds

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.appVersion.descriptions.en_us.note | Format-Text
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.appVersion.descriptions.zh_cn.note | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
