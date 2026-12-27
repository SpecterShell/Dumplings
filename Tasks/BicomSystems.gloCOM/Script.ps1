param($Context)

$ExportBicomSystemsVersions = Get-DumplingsTaskExport -From '#BicomSystems' -Key 'BicomSystemsVersions'
$ExportBicomSystemsDownloadRoot = Get-DumplingsTaskExport -From '#BicomSystems' -Key 'BicomSystemsDownloadRoot'
$ExportBicomSystemsChangelogRoot = Get-DumplingsTaskExport -From '#BicomSystems' -Key 'BicomSystemsChangelogRoot'

# Version and Installer
# Not every release directory carries every product, so take the newest version that publishes both Windows packages.
foreach ($Candidate in $ExportBicomSystemsVersions) {
  $UrlEXE = "$($ExportBicomSystemsDownloadRoot)${Candidate}/glocom/gloCOM-${Candidate}.exe"
  $UrlMSIX = "$($ExportBicomSystemsDownloadRoot)${Candidate}/glocom/gloCOM-${Candidate}.msix"
  if (((Invoke-WebRequest -Uri $UrlEXE -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) -and
    ((Invoke-WebRequest -Uri $UrlMSIX -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200)) {
    # Version
    $Context.CurrentState.Version = $Candidate
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType          = 'exe'
      InstallerUrl           = $UrlEXE
      AppsAndFeaturesEntries = @(
        [ordered]@{
          DisplayVersion = $Candidate
        }
      )
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'msix'
      InstallerUrl  = $UrlMSIX
    }
    break
  }
}
if (-not $Context.CurrentState.Contains('Version')) {
  throw 'No gloCOM installer pair was found in the Bicom Systems download index.'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesUrl = "$($ExportBicomSystemsChangelogRoot)Changelog_gloCOM_${Candidate}.pdf"
    if ((Invoke-WebRequest -Uri $ReleaseNotesUrl -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -ne 200) {
      $ReleaseNotesUrl = $null
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$UrlMSIX] = $InstallerFile = Get-TempFile -Uri $UrlMSIX
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSIX'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMSIX
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
