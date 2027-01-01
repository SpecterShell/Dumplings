param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'setup' -and $_.name -notmatch 'arm64' } -Label 'x64 setup installer'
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
      $CleanBody = $Release.body -replace '\uFEFF', '' -replace '(?s)<!--\s*fluxscale-download-guide:start\s*-->.*?<!--\s*fluxscale-download-guide:end\s*-->', ''
      $ReleaseNotesDocument = $CleanBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $FilteredNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '(?:^|[^\p{L}\p{N}])(?:Downloads?|Assets?|Checksums?|SHA-?256|Which file should I download)\b|\u4e0b\u8f7d\u6587\u4ef6|\u5b89\u88c5\u5305'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Skip) { continue }
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-?256|\.exe|\.zip|\.msi|SHA256SUMS') { continue }
        if ($Node.InnerText -match 'Do not download Source code|SHA256SUMS\.txt') { continue }
        $Node
      }

      $EnNodes = [System.Collections.Generic.List[object]]::new()
      $ZhNodes = [System.Collections.Generic.List[object]]::new()
      $InZhSection = $false
      foreach ($Node in $FilteredNodes) {
        if ($Node.Name -eq 'hr') {
          $NextNonText = $Node.NextSibling
          while ($NextNonText -and $NextNonText.Name -eq '#text' -and [string]::IsNullOrWhiteSpace($NextNonText.InnerText)) {
            $NextNonText = $NextNonText.NextSibling
          }
          if ($NextNonText -and $NextNonText.InnerText -match '[\u4e00-\u9fff]') {
            $InZhSection = $true
          }
          continue
        }
        if (-not $InZhSection -and $Node.Name -match '^h[1-6]$' -and $Node.InnerText -match '[\u4e00-\u9fff]') {
          $InZhSection = $true
        }
        if ($InZhSection) {
          $ZhNodes.Add($Node)
        } else {
          $EnNodes.Add($Node)
        }
      }

      $EnText = if ($EnNodes.Count -gt 0) { $EnNodes | Get-TextContent | Format-Text } else { $null }
      $ZhText = if ($ZhNodes.Count -gt 0) { $ZhNodes | Get-TextContent | Format-Text } else { $null }

      if (-not [string]::IsNullOrWhiteSpace($EnText)) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnText
        }
      }
      if (-not [string]::IsNullOrWhiteSpace($ZhText)) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhText
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $Update.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
