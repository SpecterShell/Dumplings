param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'x64' } -Label 'Windows x64 NSIS installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotes = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000 -and $Release.body -match '(?is)<details\b.*?</details>') {
        $CompareMatch = [regex]::Match($Release.body, 'https://github\.com/[^\s<>)"'']+/compare/[^\s<>)"'']+')
        $TrimmedBody = [regex]::Replace($Release.body, '(?is)<details\b.*?</details>', '')
        $ReleaseNotes = $TrimmedBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if ($CompareMatch.Success -and $ReleaseNotes -notmatch [regex]::Escape($CompareMatch.Value)) {
          $ReleaseNotes = (@($ReleaseNotes, "Full Changelog: $($CompareMatch.Value)") | Where-Object { $_ }) -join "`n"
        }
      }

      if ($ReleaseNotes) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
