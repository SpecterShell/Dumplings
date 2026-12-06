param($Context)

$Prefix = 'https://dl.bitsum.com/files/'
$Object1 = (Invoke-WebRequest -Uri "${Prefix}processlasso-releases.json").Content | ConvertFrom-Json -AsHashtable
$Object2 = $Object1.releases.Where({ $_.channel -eq 'beta' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Prefix + 'beta/' + $Object2.files.Keys.Where({ $_ -match '32' }, 'First')[0]
}
# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Prefix + 'beta/' + $Object2.files.Keys.Where({ $_ -match '64' }, 'First')[0]
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
