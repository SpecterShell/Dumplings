param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://myou.cvte.com/api/v1/update' -Body @{
  appKey      = 'bf4165392bdd7ca1234e0b72faa20eabe6fbea4e'
  versionCode = $Context.Status.Contains('New') ? '6.5.2.14' : $Context.LastState.Version
  platform    = 'windows_app'
}

if (-not $Object1.hasUpdate) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.targetVersionCode

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadUrl | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.updateStartTime | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.updateDesc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
