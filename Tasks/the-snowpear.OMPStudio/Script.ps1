param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/the-snowpear/omp-studio/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $SkipPattern = '^\s*(下载安装|下载|downloads?|下载\s*/\s*downloads?|独立\s*web\s*/\s*ssh|standalone\s+web\s*/\s+ssh)'

      $ReleaseNotesCNTitleNode = $ReleaseNotesObject.SelectSingleNode('./h2[normalize-space(.)="English"]')
      $ReleaseNotesCNStartNode = $ReleaseNotesObject.SelectSingleNode('./h2[normalize-space(.)="简体中文"]')
      if ($ReleaseNotesCNStartNode) { $ReleaseNotesCNStartNode = $ReleaseNotesCNStartNode.NextSibling } else { $ReleaseNotesCNStartNode = $ReleaseNotesObject.ChildNodes[0] }

      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNStartNode; $Node; $Node = $Node.NextSibling) {
        if ($ReleaseNotesCNTitleNode -and $Node -eq $ReleaseNotesCNTitleNode) { break }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match $SkipPattern
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
          if ($Skip -or $HeadingLevel -eq 1) { continue }
          $Node
          continue
        }
        if ($Skip -or $Node.Name -eq 'table') { continue }
        $Node
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
      }

      if ($ReleaseNotesCNTitleNode) {
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesCNTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match $SkipPattern
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
            if (-not $Skip) { $Node }
            continue
          }
          if ($Skip -or $Node.Name -eq 'table' -or $Node.InnerText -match '完整变更\s*/\s*Full diff') { continue }
          $Node
        }
        # ReleaseNotes (en-US)
        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if ($ReleaseNotes.Length -gt 10000) {
          $SummaryIndex = [regex]::Match($Object1.body, '(?m)^##\s').Index
          if ($SummaryIndex -gt 0) {
            $SummaryDocument = $Object1.body.Substring(0, $SummaryIndex) | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
            $ReleaseNotes = $SummaryDocument.SelectNodes('./p') | Where-Object { $_.InnerText -notmatch '[\u4e00-\u9fff]' } | Get-TextContent | Format-Text
          }
        }
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
