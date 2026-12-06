param($Context)

# There are two kinds of versions: version and version_code
# A type transform error will occur if version_code is not present and the version contains numbers >= 10
$Object1 = Invoke-RestMethod -Uri "https://rest.enpass.io/enpass/alert/?package=in.sinew.enpass.win&version=$($Context.LastState.Contains('VersionParts') ? $Context.LastState.VersionParts[0] : '6.9.5')&version_code=$($Context.LastState.Contains('VersionParts') ? $Context.LastState.VersionParts[1] : '1639')&language=en|us"

if (-not $Object1.update) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = "$($Object1.version).$($Object1.version_code)"

# For filling in the URL queries
$Context.CurrentState.VersionParts = @($Object1.version, $Object1.version_code)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.release_note | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
