param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^blood-.*-windows-x86_64\.zip$' -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FilterNodes = {
        param([string]$SkipHeadingPattern)
        $Skip = $false
        $SkippedHeadingLevel = 0
        for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match $SkipHeadingPattern
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          } elseif ($Node.Name -eq 'hr') {
            $Skip = $true
            $SkippedHeadingLevel = 1
          }
          if (-not $Skip) { $Node }
        }
      }
      $ReleaseNotesText = (& $FilterNodes '^\s*(?:Assets|Downloads?|Checksums?|SHA-256)\s*:?\s*$') | Get-TextContent | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        $ReleaseNotesText = (& $FilterNodes '^\s*(?:Improvements and fixes|Upgrading and breaking changes|Assets|Downloads?|Checksums?|SHA-256)\s*:?\s*$') | Get-TextContent | Format-Text
      }
      if ($ReleaseNotesText.Length -gt 10000) {
        $ReleaseNotesText = (& $FilterNodes '^\s*(?:Performance|Improvements and fixes|Upgrading and breaking changes|Assets|Downloads?|Checksums?|SHA-256)\s*:?\s*$') | Get-TextContent | Format-Text
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesText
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
