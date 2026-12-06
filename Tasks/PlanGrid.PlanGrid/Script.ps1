param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://plangrid-windows-installer.s3.amazonaws.com/production/UpdateManifest2.json' | Get-EmbeddedJson | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.releases_x64_win10[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.releases_x64_win10[0].downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releases_x64_win10[0].releaseDate | ConvertFrom-UnixTimeSeconds

    # # ReleaseNotes (en-US)
    # $Context.CurrentState.Locale += [ordered]@{
    #   Locale = 'en-US'
    #   Key    = 'ReleaseNotes'
    #   Value  = $Object1.releases_x64_win10[0].notes | Format-Text
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
