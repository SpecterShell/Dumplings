param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('x86_64') } -Label 'Windows x64 portable ZIP archive'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Notes = for ($Node = $Document.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if ($Skip -and $HeadingLevel -le $SkippedHeadingLevel) { $Skip = $false }
          if (-not $Skip) {
            if ($Node.Name -eq 'h1' -and $Node.InnerText.Trim() -eq $Release.tag_name) { continue }
            if ($Node.InnerText.Trim() -in 'SHA-256 Checksums', "What's Changed", 'New Contributors') {
              $Skip = $true
              $SkippedHeadingLevel = $HeadingLevel
              continue
            }
          }
        }
        if (-not $Skip) { $Node }
      }
      $ReleaseNotesText = $Notes | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesText)) {
        $CjkCount = ([regex]::Matches($ReleaseNotesText, '[\u4e00-\u9fff]')).Count
        $LatinCount = ([regex]::Matches($ReleaseNotesText, '[A-Za-z]')).Count
        if ($CjkCount -gt 30 -and $CjkCount / [Math]::Max(1, $CjkCount + $LatinCount) -gt 0.15) {
          # Clear any legacy en-US ReleaseNotes when upstream notes are Chinese
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $null
          }
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesText
          }
        } else {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesText
          }
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($Update.CandidateState.Version)"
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