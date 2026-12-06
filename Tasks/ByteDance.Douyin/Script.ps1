param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://api.toutiaoapi.com/service/settings/v3/' -Body @{
  aid             = '430651'
  device_platform = 'pc'
  from_aid        = '6383'
  from_channel    = ''
  from_version    = $Context.Status.Contains('New') ? '5.2.1' : $Context.LastState.Version
} | Read-ResponseContent | ConvertFrom-Json -AsHashtable

if (-not $Object1.data.settings.Contains('douyin_pc_update')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.settings.douyin_pc_update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.settings.douyin_pc_update.url.Replace('mix', 'ia32').Replace('x64', 'ia32')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.data.settings.douyin_pc_update.url.Replace('mix', 'x64').Replace('ia32', 'x64')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.settings_time | ConvertFrom-UnixTimeSeconds

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.douyin_pc_update.notes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
