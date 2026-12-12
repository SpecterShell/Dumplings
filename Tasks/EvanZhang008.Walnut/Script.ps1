param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
# The setup asset has a rolling name, so the electron-updater feed attached to the release decides the version.
$FeedAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -eq 'latest.yml' } -Label 'electron-updater feed'
$Feed = Invoke-WebRequest -Uri ($FeedAsset.browser_download_url | ConvertTo-UnescapedUri) | Read-ResponseContent | ConvertFrom-Yaml
$Context.CurrentState.Version = $Feed.version

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') } -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # Cross-check the feed version against the setup's PE version resource.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $SetupFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  if (($SetupFile | Read-ProductVersionFromExe) -ne $Update.CandidateState.Version) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The setup version does not match the latest.yml feed for version $($Update.CandidateState.Version)"
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
