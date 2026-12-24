param($Context)

$Feed = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Feed.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://updates.meetkalima.com/desktop-updates/releases/$($Feed.Version)/win32-x64/Kalima-$($Feed.Version)-Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Feed.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
