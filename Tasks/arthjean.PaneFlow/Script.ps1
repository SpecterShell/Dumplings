param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$MsiAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') } -Label 'Windows x64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $MsiAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $FullChangelogNode = $null
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'p' -and $Node.InnerText -match '^\s*Full Changelog:\s*https://') {
          $FullChangelogNode = $Node
          $Node
          continue
        }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Install(?:\s+and\s+validation)?|Installation|Downloads?|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }

      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $SummaryNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
        if ($FullChangelogNode) { $SummaryNodes = @($SummaryNodes) + @($FullChangelogNode) }
        $ReleaseNotes = $SummaryNodes | Get-TextContent | Format-Text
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
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
