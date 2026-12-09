param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/kunkundi/crossdesk/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      # The English section starts at the "New Features and Improvements" heading
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode('./h2[contains(text(), "New Features and Improvements")]')
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (zh-CN)
        $ChineseNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node -ne $ReleaseNotesTitleNode; $Node = $Node.NextSibling) { $Node }
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseNodes | Get-TextContent | Format-Text
        }

        # The source and packaging sections at the end are not release notes
        $EnglishEndNode = $ReleaseNotesObject.SelectSingleNode('./h2[contains(text(), "Corresponding source")]')
        $EnglishNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node -ne $EnglishEndNode; $Node = $Node.NextSibling) { $Node }
        $EnglishNotes = $EnglishNodes | Get-TextContent | Format-Text
        if ($EnglishNotes.Length -gt 10000) {
          # Release notes exceed the 10,000 character limit and are discarded
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version) exceed the length limit and thus discarded"
        } else {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnglishNotes
          }
        }

        # ReleaseNotesUrl (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
        }
      } else {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
