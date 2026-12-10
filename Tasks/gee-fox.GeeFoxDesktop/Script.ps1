param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name.Contains('x64') } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name.Contains('arm64') } -Label 'Windows arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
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
    $InEnglish = $false
    $ZhNodes = [System.Collections.Generic.List[object]]::new()
    $EnNodes = [System.Collections.Generic.List[object]]::new()
    for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*安装包清单\s*$'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
        if ($Node.InnerText -match '^\s*English Summary\s*$') { $InEnglish = $true }
      }
      if ($InEnglish) { $EnNodes.Add($Node) } elseif (-not $Skip) { $ZhNodes.Add($Node) }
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
