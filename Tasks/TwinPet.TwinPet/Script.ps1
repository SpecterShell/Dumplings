param($Context)

$Feed = Invoke-DumplingsTaskSource
$FeedPrefix = $Context.Config.Source.Options.Uri -replace 'latest\.yml$', ''

# Version
$Context.CurrentState.Version = $Feed.Version

# Installer
$SetupFile = $Feed.Files.Where({ $_.Url -like '*-x64.exe' }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $FeedPrefix $SetupFile.Url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    if ($Feed.ReleaseDate) {
      $Update.CandidateState.ReleaseTime = $Feed.ReleaseDate.ToUniversalTime()
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
