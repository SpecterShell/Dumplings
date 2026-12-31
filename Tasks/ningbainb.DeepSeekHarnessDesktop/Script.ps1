param($Context)

$Object1 = (Invoke-GitHubApi -Uri 'https://api.github.com/repos/ningbainb/deepseek-harness-desktop/releases').Where({ -not $_.prerelease -and $_.tag_name -match '^desktop-v' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^desktop-v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesCNTitleNode = $ReleaseNotesObject.SelectNodes('./h2').Where({ $_.InnerText -match "[${CJK}]" }, 'First')
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectNodes('./h2').Where({ $_.InnerText -notmatch "[${CJK}]" }, 'First')
      if ($ReleaseNotesCNTitleNode -and $ReleaseNotesTitleNode) {
        $Stop = $false
        $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'h4'); $Node = $Node.NextSibling) {
          if (-not $Stop -and $Node.Name -eq 'h3' -and $Node.InnerText -match '^\s*(?:\u9A8C\u8BC1|\u5982\u4F55\u66F4\u65B0|Verification|How to [Uu]pdate)\s*$') { $Stop = $true }
          if (-not $Stop -and -not ($Node.Name -eq 'p' -and $Node.InnerText -match 'SHA-256|QQ|\u5B98\u7F51\u52A0\u901F\u4E0B\u8F7D|\u672A\u7B7E\u540D|\u672A\u7ECF\u516C\u8BC1')) { $Node }
        }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
        }

        $Stop = $false
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'h4'); $Node = $Node.NextSibling) {
          if (-not $Stop -and $Node.Name -eq 'h3' -and $Node.InnerText -match '^\s*(?:\u9A8C\u8BC1|\u5982\u4F55\u66F4\u65B0|Verification|How to [Uu]pdate)\s*$') { $Stop = $true }
          if (-not $Stop -and -not ($Node.Name -eq 'p' -and $Node.InnerText -match 'Check for Updates|DMG or DEB|notarized|builds are unsigned|SHA-256')) { $Node }
        }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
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
