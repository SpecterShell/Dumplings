param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.doubao.com/service/settings/v3/?runtime=native&aid=1044603&channel=win&device_platform=pc&brand=doubaowork&language=zh&update_channel=release'

# Version
$Context.CurrentState.Version = $Object1.data.settings.saman_update_address.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Object1.data.settings.saman_update_address.win_x64_url "../$($Context.CurrentState.Version)/DoubaoWork_installer_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Object1.data.settings.saman_update_address.win_arm_url "../$($Context.CurrentState.Version)/DoubaoWork_Arm64_installer_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.saman_update_address.release_note | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
