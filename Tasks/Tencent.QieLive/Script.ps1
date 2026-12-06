param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://live.qq.com/api/client_app/get_download_address?platform=1'

# Version
$Context.CurrentState.Version = $Object1.data.pc_obs.version_name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.pc_obs.down_url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.pc_obs.dateline | ConvertFrom-UnixTimeSeconds

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.pc_obs.update_content | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
