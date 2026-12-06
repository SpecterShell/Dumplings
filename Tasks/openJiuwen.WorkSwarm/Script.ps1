param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://openjiuwen.com/api/downloads/versions?skip=0&limit=100'

# The latest desktop release of the WorkSwarm component
$Object2 = $Object1.items.Where({ $_.isLatest }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.label, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.downloads.windows.x86_64[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.release_date
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
