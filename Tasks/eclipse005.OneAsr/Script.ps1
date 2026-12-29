param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'setup' } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}
$CliAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.zip$' -Predicate { $_.name.Contains('windows') -and $_.name -match 'cli' } -Label 'Windows x64 command-line zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $CliAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The command-line archive carries the CLI at the root, so read the executable path from the archive.
  $Context.InstallerFiles[$Update.CandidateState.Installer[1].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[1].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = @($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName })
  $Archive.Dispose()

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
    $H1Count = 0
    $EnNodes = [System.Collections.Generic.List[object]]::new()
    $ZhNodes = [System.Collections.Generic.List[object]]::new()
    for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if ($HeadingLevel -eq 1) {
          $H1Count++
          if ($H1Count -gt 1 -or $Node.InnerText -match '——|\p{IsCJKUnifiedIdeographs}') {
            $InChinese = $true
            $Skip = $false
          }
        }
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*(?:Download|下载|macOS 安装|macOS Install)\s*$'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
      }
      if ($InChinese) { if (-not $Skip) { $ZhNodes.Add($Node) } } elseif (-not $Skip) { $EnNodes.Add($Node) }
    }

    $ZhReleaseNotes = $ZhNodes | Get-TextContent | Format-Text
    if (-not [string]::IsNullOrWhiteSpace($ZhReleaseNotes)) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ZhReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
    }

    $EnReleaseNotes = $EnNodes | Get-TextContent | Format-Text
    if (-not [string]::IsNullOrWhiteSpace($EnReleaseNotes)) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $EnReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
