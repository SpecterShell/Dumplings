param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://vibe42.ai/downloads/api/meta' -UserAgent $DumplingsBrowserUserAgent

# Version
$Context.CurrentState.Version = $Object1.windowsX86_64.version
$MinorVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.windowsX86_64.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://vibe42.ai/changelog'
    }

    $Html = Invoke-RestMethod -Uri 'https://vibe42.ai/changelog.md' -UserAgent $DumplingsBrowserUserAgent | Convert-MarkdownToHtml
    $MatchedVersion = $TaskUpdate.CandidateState.Version
    $ReleaseNotesTitleNode = $Html.SelectSingleNode("//h2[normalize-space() = '$MatchedVersion']")
    if (-not $ReleaseNotesTitleNode) {
      $MatchedVersion = $MinorVersion
      $ReleaseNotesTitleNode = $Html.SelectSingleNode("//h2[normalize-space() = '$MatchedVersion']")
    }
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://vibe42.ai/changelog#' + ($MatchedVersion -replace '\.', '')
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://vibe42.ai/zh-HANS/changelog'
    }

    $Html = Invoke-RestMethod -Uri 'https://vibe42.ai/zh-HANS/changelog.md' -UserAgent $DumplingsBrowserUserAgent | Convert-MarkdownToHtml
    $MatchedVersion = $TaskUpdate.CandidateState.Version
    $ReleaseNotesTitleNode = $Html.SelectSingleNode("//h2[normalize-space() = '$MatchedVersion']")
    if (-not $ReleaseNotesTitleNode) {
      $MatchedVersion = $MinorVersion
      $ReleaseNotesTitleNode = $Html.SelectSingleNode("//h2[normalize-space() = '$MatchedVersion']")
    }
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://vibe42.ai/zh-HANS/changelog#' + ($MatchedVersion -replace '\.', '')
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
