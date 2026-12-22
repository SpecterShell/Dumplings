param($Context)

$Feed = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Feed.Version

# Installer
# One installer serves both scopes, so Scope is omitted and the user and machine entries are both updated.
# The address is versioned and its file never changes.
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://updates.meetkalima.com/desktop-updates/releases/$($Feed.Version)/win32-x64/Kalima-$($Feed.Version)-Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Feed.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
