param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://odm.polyv.net/pkg/app/version/all_app_latest_version/'

# Version
$Context.CurrentState.Version = $Object1.data.lightGuideClient.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://soft.polyv.net/soft/electron/PolyvDirector/PolyvDirector.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.lightGuideClient.updateTime | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.lightGuideClient.updateContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
