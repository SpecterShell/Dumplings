param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ulaa.com/release/win/release-manifest.json'

# Version
$Context.CurrentState.Version = $Object1.releases[-1].chromiumVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.releases[-1].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releases[-1].release_timestamp | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
