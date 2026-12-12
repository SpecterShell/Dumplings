param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
# The Windows assets carry rolling names without the version, so the win-x64-stable channel feed decides it.
$Context.CurrentState.Version = Invoke-WebRequest -Uri ($Release.assets.Where({ $_.name -ceq 'releases.win-x64-stable.json' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri) | Read-ResponseContent | ConvertFrom-Json | ForEach-Object Assets | Where-Object { $_.Type -ceq 'Full' } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1 | Select-Object -ExpandProperty Version

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The setup is a Velopack bundle, so its embedded PE version resource cross-checks the feed version.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $SetupFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  if (($SetupFile | Read-ProductVersionFromExe) -ne $Update.CandidateState.Version) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The setup version does not match the win-x64-stable feed for version $($Update.CandidateState.Version)"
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
