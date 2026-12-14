param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# The publisher changes licensing after v0.0.8. Review the new terms before inheriting Apache-2.0.
if ([version]$Context.CurrentState.Version -ge [version]'0.1.0') {
  throw 'Review the Plinth binary license before updating the manifest.'
}

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate { $_.name.EndsWith('-windows-x64-setup.exe') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      # The English body carries the change list; the ⏬ Download heading and everything after it
      # (asset table, SHA256SUMS line, changelog link) is not release text.
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(⏬\s*)?(Downloads?|Hash(?:es)?|Checksums?|SHA-?256.*)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Skip -and $Node.InnerText -match '^\s*Full Changelog') { $Skip = $false }
        if (-not $Skip) { $Node }
      }
      $Notes = $Nodes | Get-TextContent | Format-Text
      if ($Notes) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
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

  try {
    # ReleaseNotes (zh-CN): the publisher writes the Chinese notes in the tagged CHANGELOG.zh-CN.md,
    # which the release body links. The tag keeps the URL version-specific without an anchor.
    $ChangelogUrl = "https://github.com/DEEIX-AI/plinth/blob/$($Release.tag_name)/CHANGELOG.zh-CN.md"
    $Markdown = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/DEEIX-AI/plinth/$($Release.tag_name)/CHANGELOG.zh-CN.md"
    $Document = $Markdown | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $Version = $Update.CandidateState.Version
    $Heading = $Document.SelectNodes('./h1|./h2|./h3').Where({ $_.InnerText.Trim() -match ('^v?' + [regex]::Escape($Version) + '(\s|$|[·.,:（(])') }, 'First')
    if ($Heading) {
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Heading[0].NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(下载与安装说明|Downloads?|Checksums?)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      # Drop the trailing download-link line, which is not release text.
      $Notes = (($Nodes | Get-TextContent | Format-Text) -split "`r?`n" | Where-Object { $_ -notmatch '^\s*(下载与安装说明|Release downloads)' }) -join "`n"
      if ($Notes) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }

        # ReleaseNotesUrl (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $ChangelogUrl
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No $($Update.CandidateState.Version) heading in CHANGELOG.zh-CN.md"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
