param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$InstallerX64 = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -ExcludePattern '\.delta$' -Predicate { $_.name -match 'setup' -and $_.name -match 'amd64' } -Label 'Windows amd64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerX64.browser_download_url | ConvertTo-UnescapedUri
}
$InstallerArm64 = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -ExcludePattern '\.delta$' -Predicate { $_.name -match 'setup' -and $_.name -match 'arm64' } -Label 'Windows arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerArm64.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $LocaleMap = @{
        '简体中文' = 'zh-CN'
        'English'  = 'en-US'
        '日本語'   = 'ja-JP'
        'Русский'  = 'ru-RU'
      }
      $SkipHeadingPattern = '^\s*(?:Before you install|Mirror downloads|Downloads?|Hash(?:es)?|Checksums?|SHA-256)\s*:?\s*$'
      $LocaleNodes = [ordered]@{}
      $CurrentLocale = 'en-US'
      $Skip = $false
      $SkippedHeadingLevel = 0
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          $HeadingText = $Node.InnerText.Trim()
          if ($LocaleMap.ContainsKey($HeadingText)) {
            $CurrentLocale = $LocaleMap[$HeadingText]
            $Skip = $false
            continue
          }
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $HeadingText -match $SkipHeadingPattern
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) {
          if (-not $LocaleNodes.Contains($CurrentLocale)) {
            $LocaleNodes[$CurrentLocale] = [Collections.Generic.List[object]]::new()
          }
          $LocaleNodes[$CurrentLocale].Add($Node)
        }
      }
      foreach ($Locale in $LocaleNodes.Keys) {
        $ReleaseNotes = $LocaleNodes[$Locale] | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          $Update.CandidateState.Locale += [ordered]@{
            Locale = $Locale
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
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
