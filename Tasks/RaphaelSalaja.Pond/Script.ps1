param($Context)

$Release = Invoke-DumplingsTaskSource
$Exe = @($Release.assets | Where-Object { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match '^Pond-' -and $_.name -notmatch 'debug|portable|update' })
if ($Exe.Count -ne 1) {
  throw "Expected one x64 Pond installer EXE, found $($Exe.Count)."
}

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  AppsAndFeaturesEntries = @(
    [ordered]@{ DisplayName = "Pond $($Context.CurrentState.Version)" }
  )
  InstallerUrl  = $Exe[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  $Candidate.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $null
  }

  try {
    # ReleaseTime
    $Candidate.ReleaseTime = $Release.published_at.ToUniversalTime()

    $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Release -CurrentState $Candidate

    # ReleaseNotesUrl (en-US)
    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
