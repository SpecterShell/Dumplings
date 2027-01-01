param($Context)

$Manifest = try {
  Invoke-RestMethod -Uri 'https://anoma.ly/release/darkline/desktop/stable.json'
} catch {
  if ($_.Exception.Response.StatusCode.value__ -ne 404) { throw }
  Invoke-RestMethod -Uri 'https://anoma.ly/release/darkline/desktop/dev.json'
}

# Version
$Context.CurrentState.Version = $Manifest.release.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://anoma.ly$($Manifest.release.targets.'windows-x64-setup'.url)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'exe'
  InstallerUrl  = "https://anoma.ly$($Manifest.release.targets.'windows-arm64-setup'.url)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = ([datetime]$Manifest.published_at).ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Manifest.release.notes_url)) {
      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Manifest.release.notes_url
      }
    }

    try {
      $GitHubRelease = Invoke-GitHubApi -Uri "https://api.github.com/repos/anomalyco/darkline/releases/tags/v$($Update.CandidateState.Version)"
      if (Test-HasMeaningfulReleaseBody -Body $GitHubRelease.body) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $GitHubRelease.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
