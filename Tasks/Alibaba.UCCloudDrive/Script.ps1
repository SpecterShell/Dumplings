param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://drive.uc.cn/api/client_version'

if (-not $Object1.data.winInstallerUrl.Contains('UCCloudDrive')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'The installer is not a UCCloudDrive installer'
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.winInstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.upgradeAlertModal.Where({ $_.system -eq 'windows' }, 'First')[0].descText | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
