param($Context)

$ExportNxWitnessApps = Get-DumplingsTaskExport -From '#NetworkOptix.NxWitness' -Key 'NxWitnessApps'

$Object1 = $ExportNxWitnessApps

# Version
$Context.CurrentState.Version = $Object1.releases.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "$($Object1.updatesPrefix)/$($Object1.releases.buildNumber)/$($Object1.releases.platforms.Where({ $_.name -eq 'windows' })[0].files.Where({ $_.platform -eq 'windows_x64' -and $_.appType -eq 'server' }, 'First')[0].path)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.releases.date | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.releases.releaseNotes
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://nxvms.com/api/utils/downloads/history'

    $ReleaseNotesObject = $Object2.releases.Where({ $_.version -eq $TaskUpdate.CandidateState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].releaseNotes | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
