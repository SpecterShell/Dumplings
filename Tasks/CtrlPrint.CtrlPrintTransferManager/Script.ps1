param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://apps.ctrlprint.net/apps/transfermanager/appcast.xml'

# Version
$Context.CurrentState.Version = $Object1.enclosure.Where({ try { $_.os -eq 'windows' } catch {} }, 'First')[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.enclosure.Where({ try { $_.os -eq 'windows' } catch {} }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pubDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
