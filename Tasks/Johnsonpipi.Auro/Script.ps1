param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Auro-.*-Setup-x64\.exe$' -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $TrimmedBody = ($Release.body -split '(?m)^#{1,6}\s+(?:\u9A8C\u8BC1\u8303\u56F4|Verification|Downloads?|Install(?:ation)?|SHA-256|Checksums?|\u6821\u9A8C)\b', 2)[0]
      $EnRaw = $null
      $ZhRaw = $null

      $EnSplit = $TrimmedBody -split '(?m)^#{2,3}\s+English\s*$', 2
      if ($EnSplit.Count -eq 2) {
        $ZhRaw = $EnSplit[0]
        $EnRaw = $EnSplit[1]
      } else {
        $ZhSplit = $TrimmedBody -split '(?m)^#{2,3}\s+\u4E2D\u6587\u66F4\u65B0\u8BF4\u660E\s*$', 2
        if ($ZhSplit.Count -eq 2) {
          $EnRaw = $ZhSplit[0]
          $ZhRaw = $ZhSplit[1]
        }
      }

      if ($EnRaw -and $ZhRaw) {
        $EnDocument = $EnRaw | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $EnBlocks = [System.Collections.Generic.List[string]]::new()
        for ($Node = $EnDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Install(?:ation)?|Verification|\u9A8C\u8BC1\u8303\u56F4|SHA-256|Checksums?|\u6821\u9A8C)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip) { continue }
          if ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|msi|zip)\b|Download|Installer') { continue }
          if ($Node.Name -in @('ul', 'ol') -and $Node.InnerText -match '\b(?:DMG|EXE installer|Setup-x64\.exe|-arm64\.dmg|ad hoc signed|notarized|SmartScreen)\b') { continue }
          if ($Node.Name -eq 'p' -and $Node.InnerText -match 'On Mac, drag|per-user installer|Website\s*\u00B7') { continue }

          $Text = $Node | Get-TextContent | Format-Text
          if ($Node.Name -in @('p', 'blockquote')) {
            $Text = ($Text -replace '(?i)(?:^|\s)[^.]*(?:SHA-256|checksums?|ad hoc signed|notarized|unsigned|SmartScreen)[^.]*\.?', '') | Format-Text
          }
          if (-not [string]::IsNullOrWhiteSpace($Text)) { $EnBlocks.Add($Text) }
        }
        if ($EnBlocks.Count -gt 0) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = ($EnBlocks -join "`n") | Format-Text
          }
        }

        $ZhDocument = $ZhRaw | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ZhBlocks = [System.Collections.Generic.List[string]]::new()
        for ($Node = $ZhDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:\u4E0B\u8F7D\u4E0E\u5B89\u88C5|\u4E0B\u8F7D|\u5B89\u88C5|\u9A8C\u8BC1\u8303\u56F4|SHA-256|\u6821\u9A8C)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip) { continue }
          if ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|msi|zip)\b|\u4E0B\u8F7D|\u5B89\u88C5\u65B9\u5F0F|Installer|Download') { continue }
          if ($Node.Name -in @('ul', 'ol') -and $Node.InnerText -match '\.(?:exe|dmg)\b|\u62D6\u5165|\u5B89\u88C5\u5411\u5BFC') { continue }
          if ($Node.Name -eq 'p' -and $Node.InnerText -match '\u62D6\u5165|\u5B89\u88C5\u5411\u5BFC|Website\s*\u00B7') { continue }

          $Text = $Node | Get-TextContent | Format-Text
          if ($Node.Name -in @('p', 'blockquote')) {
            $Text = ($Text -replace '[^\u3002\uFF01\uFF1F\r\n]*(?:SHA-256|\u6821\u9A8C\u503C|\u4E34\u65F6\u7B7E\u540D|\u672A\u7ECF Apple \u516C\u8BC1|\u672A\u7B7E\u540D|SmartScreen)[^\u3002\uFF01\uFF1F\r\n]*[\u3002\uFF01\uFF1F]?', '') | Format-Text
          }
          if (-not [string]::IsNullOrWhiteSpace($Text)) { $ZhBlocks.Add($Text) }
        }
        if ($ZhBlocks.Count -gt 0) {
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = ($ZhBlocks -join "`n") | Format-Text
          }
        }
      } else {
        $FallbackDocument = $TrimmedBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $FallbackNodes = for ($Node = $FallbackDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Install(?:ation)?|Verification|\u9A8C\u8BC1\u8303\u56F4|SHA-256|Checksums?|\u6821\u9A8C)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|msi|zip)\b|Download|Installer')) { $Node }
        }
        $FallbackText = $FallbackNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($FallbackText)) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $FallbackText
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
