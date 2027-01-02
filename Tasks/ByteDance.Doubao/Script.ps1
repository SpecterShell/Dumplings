param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.doubao.com/service/settings/v3/?device_platform=web&brand=doubao&aid=582478'

$TargetVersion = $Global:DumplingsPreference['TargetVersion']

# Version
$Context.CurrentState.Version = $TargetVersion ? $TargetVersion : $Object1.data.settings.saman_update_address.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerType = 'exe'
  InstallerUrl = Join-Uri $Object1.data.settings.saman_update_address.win_x64_url "../$($Context.CurrentState.Version)/Doubao_installer_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerType = 'exe'
  InstallerUrl = Join-Uri $Object1.data.settings.saman_update_address.win_x64_url "../$($Context.CurrentState.Version)/Doubao_Arm64_installer_$($Context.CurrentState.Version).exe"
}

if ($TargetVersion) {
  # A targeted run rewrites a published version instead of the version the source serves, so the
  # state that tracks the served version is left untouched and only the submission runs.
  Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true; HistoricalUpdate = $true }
  return
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.saman_update_address.release_note | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
