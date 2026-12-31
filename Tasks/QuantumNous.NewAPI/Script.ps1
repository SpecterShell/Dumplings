param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/QuantumNous/new-api/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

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
      $FullChangelogMatch = [regex]::Match($Object1.body, '(?m)^\*\*Full Changelog\*\*:.*$')
      $FullChangelogLine = if ($FullChangelogMatch.Success) { $FullChangelogMatch.Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text } else { '' }

      $ZhMatch = [regex]::Match($Object1.body, '(?ms)^##\s+\u4E2D\u6587\s*\r?\n(.*?)(?=^##\s+(?:English|What''s Changed|New Contributors)\b|\z)')
      $EnMatch = [regex]::Match($Object1.body, '(?ms)^##\s+English\s*\r?\n(.*?)(?=^##\s+(?:What''s Changed|New Contributors)\b|\z)')

      if ($ZhMatch.Success -and $EnMatch.Success) {
        $ZhText = $ZhMatch.Groups[1].Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($FullChangelogLine) -and ($ZhText.Length + $FullChangelogLine.Length + 1) -le 10000) {
          $ZhText = "$ZhText`n$FullChangelogLine" | Format-Text
        }
        if (-not [string]::IsNullOrWhiteSpace($ZhText)) {
          # ReleaseNotes (zh-CN)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ZhText
          }
        }

        $EnText = $EnMatch.Groups[1].Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($FullChangelogLine) -and ($EnText.Length + $FullChangelogLine.Length + 1) -le 10000) {
          $EnText = "$EnText`n$FullChangelogLine" | Format-Text
        }
        if (-not [string]::IsNullOrWhiteSpace($EnText)) {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnText
          }
        }
      } else {
        $ReleaseNotesText = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if ($ReleaseNotesText.Length -gt 10000) {
          $TrimmedBody = ($Object1.body -split '(?m)^##\s+New Contributors\b', 2)[0]
          $ReleaseNotesText = $TrimmedBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          if ($ReleaseNotesText.Length -gt 10000) {
            $TrimmedBody = ($Object1.body -split "(?m)^##\s+What's Changed\b", 2)[0]
            $ReleaseNotesText = $TrimmedBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          }
          if (-not [string]::IsNullOrWhiteSpace($FullChangelogLine) -and $ReleaseNotesText -notmatch 'Full Changelog:' -and ($ReleaseNotesText.Length + $FullChangelogLine.Length + 1) -le 10000) {
            $ReleaseNotesText = "$ReleaseNotesText`n$FullChangelogLine" | Format-Text
          }
        }
        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesText)) {
          # ReleaseNotes (zh-CN)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesText
          }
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
