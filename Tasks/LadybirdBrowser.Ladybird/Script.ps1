param($Context)

$Releases = (Invoke-RestMethod -Uri 'https://download.ladybird.org/releases.json').releases
$Release = $Releases | Where-Object {
  @($_.downloads | Where-Object { $_.platform -eq 'Windows' -and $_.architecture -eq 'x64' -and $_.name -match '\.exe$' }).Count -gt 0
} | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Release.version

# Installer
$X64Download = $Release.downloads | Where-Object { $_.platform -eq 'Windows' -and $_.architecture -eq 'x64' -and $_.name -match '\.exe$' } | Select-Object -First 1
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Download.url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = ([DateTimeOffset]::Parse($Release.published)).UtcDateTime

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.release_notes
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
