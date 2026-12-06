param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.pvsyst.com/download/versions/english.xml'

# Version
$Context.CurrentState.Version = $Object1.releases.release[-1].version[@('major', 'minor', 'release', 'build')].'#text' -join '.'

# RealVersion
$Context.CurrentState.RealVersion = $Object1.releases.release[-1].version[@('major', 'minor', 'release')].'#text' -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.releases.release[-1].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releases.release[-1].date | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releases.release[-1].release_notes | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://www.pvsyst.com/help/release-notes/index.html#$($Context.CurrentState.RealVersion)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
