param($Context)

$Object1 = (Invoke-GitHubApi -Uri 'https://api.github.com/repos/apache/maka/releases').Where({
  $_.tag_name -match '^v\d' -and $_.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }).Count -gt 0
}, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Install(?:ation)?|Hash(?:es)?|Checksums?|SHA-?256)\s*:?\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      $ReleaseNotes = if ($ReleaseNotesNodes) { $ReleaseNotesNodes | Get-TextContent | Format-Text } else { $null }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # try {
  #   # The GitHub release body is a build announcement, so CHANGELOG.md is the release-notes source.
  #   # ReleaseNotesUrl (en-US)
  #   $TaskUpdate.CandidateState.Locale += [ordered]@{
  #     Locale = 'en-US'
  #     Key    = 'ReleaseNotesUrl'
  #     Value  = $ReleaseNotesUrl = 'https://github.com/apache/maka/blob/HEAD/CHANGELOG.md'
  #   }

  #   $Object2 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/apache/maka/HEAD/CHANGELOG.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

  #   $ReleaseNotesTitleNode = $Object2.SelectSingleNode("/h2[contains(text(), '$($TaskUpdate.CandidateState.Version)')]")
  #   if ($ReleaseNotesTitleNode) {
  #     $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
  #     # ReleaseNotes (en-US)
  #     $TaskUpdate.CandidateState.Locale += [ordered]@{
  #       Locale = 'en-US'
  #       Key    = 'ReleaseNotes'
  #       Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
  #     }

  #     # ReleaseNotesUrl (en-US)
  #     $TaskUpdate.CandidateState.Locale += [ordered]@{
  #       Locale = 'en-US'
  #       Key    = 'ReleaseNotesUrl'
  #       Value  = $ReleaseNotesUrl + '#' + ($ReleaseNotesTitleNode.InnerText -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()
  #     }
  #   } else {
  #     Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
