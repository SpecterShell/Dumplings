param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.retouchpics.com/service/settings/v3/?aid=843927&channel=official&device_platform=pc&app_arch=x64&from_aid=843927&from_version=0.0.0&version_code=0.0.0&update_download_mode_version=1'
$UpdateConfig = $Object1.data.settings.pc_update_config
if (-not $UpdateConfig.version -or -not $UpdateConfig.url) {
  throw 'Missing version or url in pc_update_config.'
}

# Version
$Context.CurrentState.Version = $UpdateConfig.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $UpdateConfig.url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    if (-not [string]::IsNullOrWhiteSpace($UpdateConfig.notes)) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $UpdateConfig.notes | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
