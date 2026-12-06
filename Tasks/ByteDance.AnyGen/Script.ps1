param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.anygen.io/service/settings/v3/?aid=835156&device_id=0&device_platform=pc&channel=website'

# Version
$Context.CurrentState.Version = $Object1.data.settings.app_version_update.app_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Object1.data.settings.app_version_update.base_url "win32-x64/anygen-$($Context.CurrentState.Version)-x64-setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.app_version_update.desc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
