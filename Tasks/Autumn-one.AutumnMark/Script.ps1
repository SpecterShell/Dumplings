param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 NSIS installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -notmatch 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Hash(es)?|Checksums?|SHA-?256|Verifying downloads?|First installation|[^\p{L}\p{Nd}\r\n]*Note for macOS users)\b'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      $NotesNodes = @($ReleaseNotesNodes | Where-Object { $_.Name -ne '#text' -and -not [string]::IsNullOrWhiteSpace($_.InnerText) })
      $EnglishHeadingIndex = -1
      $ChineseHeadingIndex = -1
      for ($i = 0; $i -lt $NotesNodes.Count; $i++) {
        $Node = $NotesNodes[$i]
        if ($Node.Name -match '^h[1-6]$') {
          if ($EnglishHeadingIndex -lt 0 -and $Node.InnerText -notmatch '[\u4e00-\u9fff]') { $EnglishHeadingIndex = $i }
          if ($ChineseHeadingIndex -lt 0 -and $Node.InnerText -match '[\u4e00-\u9fff]') { $ChineseHeadingIndex = $i }
        }
      }
      if ($ChineseHeadingIndex -ge 0 -and $EnglishHeadingIndex -ge 0) {
        if ($ChineseHeadingIndex -lt $EnglishHeadingIndex) {
          $ChineseNodes = @($NotesNodes[0..($EnglishHeadingIndex - 1)])
          $EnglishNodes = @($NotesNodes[$EnglishHeadingIndex..($NotesNodes.Count - 1)])
        } else {
          $EnglishNodes = @($NotesNodes[0..($ChineseHeadingIndex - 1)])
          $ChineseNodes = @($NotesNodes[$ChineseHeadingIndex..($NotesNodes.Count - 1)])
        }
      } elseif ($ChineseHeadingIndex -ge 0) {
        $ChineseNodes = $NotesNodes
        $EnglishNodes = @()
      } else {
        $EnglishNodes = $NotesNodes
        $ChineseNodes = @()
      }
      if ($EnglishNodes.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishNodes | Get-TextContent | Format-Text
        }
      }
      if ($ChineseNodes.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful ReleaseNotes (en-US) body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update