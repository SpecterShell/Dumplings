param($Context)

$Release = Invoke-DumplingsTaskSource

# Version: upstream permission is limited to this release.
if ($Release.tag_name -cne 'v0.7.0' -or $Release.draft -or $Release.prerelease) {
  throw 'Only the public v0.7.0 release is approved for WinGet.'
}
$Context.CurrentState.Version = '0.7.0'

# Installer
$Prefix = 'liora-gallery-v0.7.0-windows-x64-without-fonts'
$Exe = @($Release.assets | Where-Object { $_.name -ceq "$Prefix-setup.exe" })
$Msi = @($Release.assets | Where-Object { $_.name -ceq "$Prefix.msi" })
if ($Exe.Count -ne 1 -or $Msi.Count -ne 1) {
  throw 'Expected exactly one without-fonts Gallery setup EXE and one MSI.'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  Scope         = 'user'
  InstallerUrl  = $Exe[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = $Msi[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # ReleaseTime
  $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

  # ReleaseNotesUrl (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $Release.html_url
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Update
