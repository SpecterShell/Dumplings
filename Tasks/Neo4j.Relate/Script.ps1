param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Assets = @($Release.assets | Where-Object {
    $_.name.EndsWith('.exe') -and
    $_.name.Contains('amd64') -and
    $_.name -match 'windows' -and
    $_.name -match '^relate-' -and
    $_.name -notmatch 'debug|symbols|sha256|sig'
  })
if ($Assets.Count -ne 1) {
  throw "Expected one Windows amd64 portable asset for Neo4j.Relate, found $($Assets.Count)."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Assets[0].browser_download_url | ConvertTo-UnescapedUri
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

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $HighlightsHeading = $ReleaseNotesDocument.SelectSingleNode("./h3[normalize-space(.)='Highlights']")
      if ($HighlightsHeading) {
        $ReleaseNotesNodes = for ($Node = $HighlightsHeading; $Node; $Node = $Node.NextSibling) {
          if ($Node -ne $HighlightsHeading -and $Node.Name -in @('h2', 'h3')) { break }
          $Node
        }
      } else {
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -eq 'h2' -and $Node.InnerText -match "What's Changed|New Contributors") { break }
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256)\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
        }
      }
      $Notes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($Notes) {
        $Candidate.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
        $Candidate.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
