param($Context)

$Object1 = Invoke-RestMethod -Uri "https://api.toutiaoapi.com/service/settings/v3/?aid=430651&device_platform=pc&from_version=$($Context.Status.Contains('New') ? '1.1.7' : $Context.LastState.Version)"

# Version
$Context.CurrentState.Version = $Object1.data.settings.doudian_pc_update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.data.settings.doudian_pc_update.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.doudian_pc_update.notes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
