param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/storytold/craft-anything/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture  = 'x86'
#   InstallerType = 'wix'
#   InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'windows' -and $_.name.Contains('x86') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
# }
$Context.CurrentState.Installer += [ordered]@{
  Query        = [ordered]@{ Architecture = 'x64' }
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'windows' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Query        = [ordered]@{ Architecture = 'arm64' }
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'windows' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $FullChangelogMatch = [regex]::Match($Object1.body, '(?m)^\*\*Full Changelog\*\*:.*$')
      $FullChangelogLine = if ($FullChangelogMatch.Success) { $FullChangelogMatch.Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text } else { '' }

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
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesText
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
