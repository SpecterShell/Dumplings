param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'
$Context.CurrentState.RealVersion = ($Context.CurrentState.Version -split '\.')[0..2] -join '.'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'setup' } -Label 'Windows x64 NSIS setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}
$MsiAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.msi$' -Predicate { $_.name.Contains('x64') } -Label 'Windows x64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $MsiAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'zh-CN'
    Key    = 'ReleaseNotesUrl'
    Value  = $Release.html_url
  }
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $Release.html_url
  }

  if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
    $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $Skip = $false
    $SkippedHeadingLevel = 0
    $InChinese = $false
    $EnNodes = [System.Collections.Generic.List[object]]::new()
    $ZhNodes = [System.Collections.Generic.List[object]]::new()
    for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*(?:📦\s*)?Official Build Artifacts'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
        if ($Node.InnerText -match '中文更新说明') { $InChinese = $true }
      }
      if ($Node.Name -eq 'p' -and $Node.InnerText -match '^Full Changelog:') { $EnNodes.Add($Node); continue }
      if ($Skip) { continue }
      if ($Node.Name -eq 'p' -and $Node.SelectSingleNode('./strong') -and $Node.SelectSingleNode('./em[preceding-sibling::br]')) {
        $EnNodes.Add($Node.SelectSingleNode('./strong'))
        $ZhNodes.Add($Node.SelectSingleNode('./em'))
      } elseif ($InChinese) { $ZhNodes.Add($Node) } else { $EnNodes.Add($Node) }
    }

    # ReleaseNotes (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ZhNodes | Get-TextContent | Format-Text
    }
    # ReleaseNotes (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $EnNodes | Get-TextContent | Format-Text
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
