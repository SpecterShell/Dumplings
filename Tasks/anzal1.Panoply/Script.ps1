param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$TagVersion = $Release.tag_name -replace '^v'
$Context.CurrentState.Version = if ($TagVersion -match '^\d+\.\d+\.\d+$') { "$TagVersion.0" } else { $TagVersion }

# Installer
$X64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 msi' -Predicate { $_.name -match '^Panoply-\d' -and $_.name.EndsWith('.msi') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $X64.browser_download_url | ConvertTo-UnescapedUri
}

$Arm64 = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 msi' -Predicate { $_.name -match '^Panoply-\d' -and $_.name.EndsWith('.msi') -and $_.name.Contains('arm64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = $Arm64.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $SkipPattern = '^\s*(Downloads?|Install(?:\s+in\s+one\s+line)?|Installation|Hash(?:es)?|Checksums?|SHA-256|Verify a download:?|This release is unsigned\b)'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match $SkipPattern
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        } elseif ($Node.Name -eq 'p' -and $Node.FirstChild -and $Node.FirstChild.Name -eq 'strong') {
          $SectionTitle = $Node.FirstChild.InnerText.Trim()
          if ($SectionTitle -match $SkipPattern) {
            $Skip = $true
            $SkippedHeadingLevel = 7
          } else {
            $Skip = $false
            $SkippedHeadingLevel = 0
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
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
