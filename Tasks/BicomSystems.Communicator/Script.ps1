param($Context)

# Not every release directory carries every product, so take the newest version that publishes this one.
foreach ($Candidate in $Global:DumplingsStorage.BicomSystemsVersions) {
  $Url = "$($Global:DumplingsStorage.BicomSystemsDownloadRoot)${Candidate}/communicator/Communicator-${Candidate}.exe"
  if ((Invoke-WebRequest -Uri $Url -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
    # Version
    $Context.CurrentState.Version = $Candidate
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'exe'
      InstallerUrl  = $Url
    }
    break
  }
}
if (-not $Context.CurrentState.Contains('Version')) {
  throw 'No Communicator installer was found in the Bicom Systems download index.'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesUrl = "$($Global:DumplingsStorage.BicomSystemsChangelogRoot)Changelog_Communicator_${Candidate}.pdf"
    if ((Invoke-WebRequest -Uri $ReleaseNotesUrl -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -ne 200) {
      $ReleaseNotesUrl = $null
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
