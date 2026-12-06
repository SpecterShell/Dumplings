param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.aver.com/AVerTouchWindows/check4Update/update.cfg' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.OTA.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.OTA.Path | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.OTA.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
