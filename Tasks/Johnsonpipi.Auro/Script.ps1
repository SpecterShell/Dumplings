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
      $BodyParts = $Release.body -split '(?m)^##\s+English\s*$', 2
      if ($BodyParts.Count -eq 2) {
        $EnRaw = ($BodyParts[1] -split '(?m)^#{1,6}\s+(?:验证范围|Verification|Downloads?|Install(?:ation)?|SHA-256|Checksums?|校验)\b', 2)[0]
        $EnDocument = $EnRaw | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $EnBlocks = [System.Collections.Generic.List[string]]::new()
        for ($Node = $EnDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Install(?:ation)?|Verification|验证范围|SHA-256|Checksums?|校验)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip) { continue }
          if ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|msi|zip)\b|Download|Installer') { continue }
          if ($Node.Name -in @('ul', 'ol') -and $Node.InnerText -match '\b(?:DMG|EXE installer|Setup-x64\.exe|-arm64\.dmg|ad hoc signed|notarized|SmartScreen)\b') { continue }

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

        $ZhDocument = $BodyParts[0] | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ZhBlocks = [System.Collections.Generic.List[string]]::new()
        for ($Node = $ZhDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:下载与安装|下载|安装|验证范围|SHA-256|校验)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip) { continue }
          if ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|msi|zip)\b|下载|安装方式|Installer|Download') { continue }
          if ($Node.Name -in @('ul', 'ol') -and $Node.InnerText -match '\.(?:exe|dmg)\b|拖入|安装向导') { continue }

          $Text = $Node | Get-TextContent | Format-Text
          if ($Node.Name -in @('p', 'blockquote')) {
            $Text = ($Text -replace '[^。！？\r\n]*(?:SHA-256|校验值|临时签名|未经 Apple 公证|未签名|SmartScreen)[^。！？\r\n]*[。！？]?', '') | Format-Text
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
        $FallbackDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $FallbackNodes = for ($Node = $FallbackDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:Downloads?|Install(?:ation)?|Verification|验证范围|SHA-256|Checksums?|校验)\b'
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
