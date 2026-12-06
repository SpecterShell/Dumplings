param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://open.lkcoffee.com/cli/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.latest

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'amd64' }, 'First')[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'arm64' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
