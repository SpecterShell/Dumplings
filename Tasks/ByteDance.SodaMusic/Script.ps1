param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://conf.qishui.com/service/settings/v3/?aid=386088').Content | ConvertFrom-Json -AsHashtable

if (-not $Object1.data.settings.Contains('update_info')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Context.CurrentState.Version = $Object1.data.settings.update_info.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x86'
  InstallerUrl    = $Object1.data.settings.update_info.win32.ia32.url
  InstallerSha256 = $Object1.data.settings.update_info.win32.ia32.sha256
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = $Object1.data.settings.update_info.win32.x64.url
  InstallerSha256 = $Object1.data.settings.update_info.win32.x64.sha256
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.update_info.layoutInfo.updateDialogContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
