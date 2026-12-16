param($Context)

$ExportPTVDownloads = Get-DumplingsTaskExport -From '#PTV' -Key 'PTVDownloads'

$Object1 = $ExportPTVDownloads
$Object2 = $Object1.categories.Where({ $_.id -eq 'VISWALK' }, 'First')[0]
$Object3 = $Object2.items.Where({ $_.fileType -eq 'setup' -and $_.isLatest -and $_.edition -eq '64 bit' -and $_.description -eq 'PTV Viswalk' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://cgi.ptvgroup.com/visionSetups/Setups/$($Object3.relPath)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object3.date

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://cgi.ptvgroup.com/visionSetups/Setups/$($Object2.items.Where({ $_.fileType -eq 'doc' -and $_.isLatest -and $_.description -eq 'Release Notes' -and $_.version -eq $Object3.version }, 'First')[0].relPath)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
