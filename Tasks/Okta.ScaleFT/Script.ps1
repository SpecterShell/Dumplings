param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dist.scaleft.com/repos/windows/stable/amd64/windows-client/dull.json'

# Version
$Context.CurrentState.Version = $Object1.releases[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://dist.scaleft.com/repos/windows/stable/amd64/windows-client/$($Object1.releases[0].links[0].href)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releases[0].date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
