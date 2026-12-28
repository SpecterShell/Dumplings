param($Context)

$Feed = [xml](Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Ross-Patterson/Portals-Desktop-Organization/main/current-version.xml' | Read-ResponseContent)

# Version
$Context.CurrentState.Version = $Feed.item.version.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Feed.item.url.Trim()
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $ChangelogUrl = $Feed.item.changelog.Trim()
    if ($ChangelogUrl) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = Invoke-WebRequest -Uri $ChangelogUrl | Read-ResponseContent | Format-Text
      }
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://portals-app.com/changelog/'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
