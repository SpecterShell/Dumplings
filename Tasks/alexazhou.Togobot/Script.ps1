param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/alexazhou/togobot/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    $ReleaseNotesLocale = 'zh-CN'
    # A body holding only the version string is treated as no release notes
    if (-not [string]::IsNullOrWhiteSpace($Object1.body) -and $Object1.body.Trim() -cne $Context.CurrentState.Version) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesCNTitleNode = $ReleaseNotesObject.ChildNodes[0]
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectNodes('./hr')
      if ($ReleaseNotesTitleNode -and $ReleaseNotesCNTitleNode) {
        $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
        }

        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No bilingual release notes for version $($TaskUpdate.CandidateState.Version)"
        $ReleaseNotes = $ReleaseNotesObject | Get-TextContent | Format-Text
        $CjkCount = [regex]::Matches($ReleaseNotes, '[一-龥]').Count
        $LatinCount = [regex]::Matches($ReleaseNotes, '[A-Za-z]').Count
        $ReleaseNotesLocale = if ($CjkCount -gt $LatinCount) { 'zh-CN' } else { 'en-US' }
        # ReleaseNotes
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = $ReleaseNotesLocale
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = $ReleaseNotesLocale
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
