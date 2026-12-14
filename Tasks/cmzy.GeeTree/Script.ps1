param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate { $_.name.EndsWith('-setup.exe') -and $_.name -match '^GeeTree_x64-' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    foreach ($Language in 'en-US', 'zh-CN') {
      # ReleaseNotesUrl
      $Update.CandidateState.Locale += [ordered]@{
        Locale = $Language
        Key    = 'ReleaseNotesUrl'
        Value  = $Release.html_url
      }
    }

    if ($Release.body) {
      # The body is one language block per section: English first, then a 中文 heading. Each
      # section ends with its own download table, requirements and checksum instructions.
      $English, $Chinese = $Release.body -split '(?m)^## 中文\s*$'

      $SkipPattern = '^\s*(Download and install|Downloads?|Verify.*|Requirements|Hash(?:es)?|Checksums?|下载与安装|下载.*|校验.*|系统要求)\s*$'
      foreach ($Locale in @( @{ Tag = 'en-US'; Text = $English }, @{ Tag = 'zh-CN'; Text = $Chinese } )) {
        if ([string]::IsNullOrWhiteSpace($Locale.Text)) { continue }
        $Document = $Locale.Text | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match $SkipPattern
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip -and $Node.InnerText -match '^\s*(Full Changelog|查看完整变更)') { $Skip = $false }
          if (-not $Skip) { $Node }
        }
        $Notes = $Nodes | Get-TextContent | Format-Text
        # Drop trailing support links and checksum instructions that are not change entries.
        $Notes = ($Notes -split "`r?`n" | Where-Object { $_ -notmatch '^\s*(Found a problem|遇到问题|brew install|Get-FileHash|shasum|sha256sum|\*\*(Verify|校验))' }) -join "`n"
        if ($Notes) {
          # ReleaseNotes
          $Update.CandidateState.Locale += [ordered]@{
            Locale = $Locale.Tag
            Key    = 'ReleaseNotes'
            Value  = $Notes
          }
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($($Locale.Tag)) for version $($Update.CandidateState.Version)"
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
