param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.screenpresso.com/binaries/version4.xml'

# Version
$Context.CurrentState.Version = $Object1.checkforupdate.latestversion.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = $Object1.checkforupdate.latestversion.downloadurl
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = $Object1.checkforupdate.latestversion.downloadurl | Split-Uri -Parent | Join-Uri -ChildUri 'ScreenpressoSetup.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = $Object1.checkforupdate.latestversion.downloadurlmsix
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.checkforupdate.latestversion.builddate | Get-Date -Format 'yyyy-MM-dd'

  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl (en-US)
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://www.screenpresso.com/releases/'
  }
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'de-DE'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://www.screenpresso.com/de/softwareveroffentlichung/'
  }
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'fr-FR'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://www.screenpresso.com/fr/versions/'
  }

  try {
    $Object2 = Invoke-WebRequest -Uri $Object1.checkforupdate.latestversion.releasesummary | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h1[contains(@class, 'sp-release-version') and contains(., '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[contains(@class, "sp-release-content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.checkforupdate.latestversion.releaseurl
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'de-DE'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.checkforupdate.latestversion.releaseurl.Replace('releases', 'de/softwareveroffentlichung')
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'fr-FR'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.checkforupdate.latestversion.releaseurl.Replace('releases', 'fr/versions')
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
