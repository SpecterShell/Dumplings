param($Context)

$Manifest = Invoke-RestMethod -Uri 'https://teamwork-graph.atlassian.com/cli/manifest.json'
if (-not $Manifest.windowsMsiPublished) {
  throw 'The Teamwork Graph CLI manifest reports windowsMsiPublished=false.'
}

# Version
$Version = $Manifest.windowsMsiVersion
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://teamwork-graph.atlassian.com/cli/candidates/$Version/twg-windows-x64-v$Version.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = "https://teamwork-graph.atlassian.com/cli/candidates/$Version/twg-windows-arm64-v$Version.msi"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = ([datetimeoffset]$Manifest.publishedAt).UtcDateTime

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Manifest.releaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
