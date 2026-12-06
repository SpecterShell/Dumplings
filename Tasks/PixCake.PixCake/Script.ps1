param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.pixcakeai.com/v1/app/update_config' -Body @{
  app_type  = '12'
  is_manual = '1'
  version   = $Context.Status.Contains('New') ? '9.2.0-23' : $Context.LastState.Version
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.data.package_download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.UpdatedAt.ToUniversalTime()

    $Object2 = $Object1.data.release_note | ConvertFrom-Json

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += @{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.updateContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
