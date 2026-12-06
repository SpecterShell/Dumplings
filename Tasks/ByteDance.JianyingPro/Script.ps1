param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://is.snssdk.com/service/settings/v3/' -Body @{
    device_platform = 'windows'
    os_version      = '10.0.22000'
    aid             = '3704'
    iid             = '0'
    version_code    = $Context.LastState.Contains('VersionCode') ? $Context.LastState.VersionCode : '197888'
    rom_version     = '0'
  }).Content | ConvertFrom-Json -AsHashtable

if (-not $Object1.data.settings.Contains('update_reminder')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# VersionCode
$Context.CurrentState.VersionCode = $VersionCode = $Object1.data.settings.update_reminder.lastest_stable_version

# Version
$Context.CurrentState.Version = @(
  [math]::Floor($VersionCode / 256 / 256).ToString()
  [math]::Floor($VersionCode / 256 % 256).ToString()
  [math]::Floor($VersionCode % 256).ToString()
  $Object1.data.settings.update_reminder.lastest_stable_builder_number.ToString()
) -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.settings.update_reminder.lastest_stable_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.update_reminder.lastest_stable_update_content | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
