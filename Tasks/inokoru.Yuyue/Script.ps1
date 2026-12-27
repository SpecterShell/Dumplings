param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Yuyue-\d.*-windows-x64-Setup\.exe$' -Label 'x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Yuyue-\d.*-windows-arm64-Setup\.exe$' -Label 'arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FullChangelogMatch = [regex]::Match($Release.body, '(?m)^\*{0,2}Full Changelog\*{0,2}:\s*(https://\S+)')
      $FullChangelogLine = if ($FullChangelogMatch.Success) { "Full Changelog: $($FullChangelogMatch.Groups[1].Value)" } else { $null }

      $ZhCnHeading = $ReleaseNotesDocument.SelectNodes('./h2[normalize-space(.)="简体中文"]')
      $EnHeading = $ReleaseNotesDocument.SelectNodes('./h2[normalize-space(.)="English"]')
      if ($ZhCnHeading -or $EnHeading) {
        if ($ZhCnHeading) {
          $ZhCnNodes = for ($Node = $ZhCnHeading[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'hr'); $Node = $Node.NextSibling) { $Node }
          $ZhCnText = $ZhCnNodes | Get-TextContent | Format-Text
          if (-not [string]::IsNullOrWhiteSpace($ZhCnText)) {
            if ($FullChangelogLine) { $ZhCnText = "$ZhCnText`n`n$FullChangelogLine" }
            # ReleaseNotes (zh-CN)
            $Update.CandidateState.Locale += [ordered]@{
              Locale = 'zh-CN'
              Key    = 'ReleaseNotes'
              Value  = $ZhCnText
            }
          }
        }
        if ($EnHeading) {
          $EnNodes = for ($Node = $EnHeading[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'hr'); $Node = $Node.NextSibling) { $Node }
          $EnText = $EnNodes | Get-TextContent | Format-Text
          if (-not [string]::IsNullOrWhiteSpace($EnText)) {
            if ($FullChangelogLine) { $EnText = "$EnText`n`n$FullChangelogLine" }
            # ReleaseNotes (en-US)
            $Update.CandidateState.Locale += [ordered]@{
              Locale = 'en-US'
              Key    = 'ReleaseNotes'
              Value  = $EnText
            }
          }
        }
      } else {
        $ReleaseSections = ($Release.body -split "`r?`n`r?`n", 2)
        if ($ReleaseSections.Count -eq 2 -and $ReleaseSections[0] -match '\p{IsCJKUnifiedIdeographs}' -and $ReleaseSections[1] -notmatch '\p{IsCJKUnifiedIdeographs}') {
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseSections[0] | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          }
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseSections[1] | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          }
        } else {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          }
        }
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
