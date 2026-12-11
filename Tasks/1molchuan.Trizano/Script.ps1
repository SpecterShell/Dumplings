param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'amd64' } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $Skip = $false
    $SkippedHeadingLevel = 0
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*(安装包|下载|校验和|SHA-256)\s*$'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
      }
      if (-not $Skip) { $Node }
    }

    # ReleaseNotes (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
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
