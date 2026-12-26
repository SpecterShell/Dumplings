param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Micasa-.*-x64\.msi$' -Label 'x64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseSections = ($Release.body -split "`r?`n---`r?`n", 2)
      $LocaleSections = if ($ReleaseSections.Count -eq 2) {
        @(
          [ordered]@{ Locale = 'zh-CN'; Body = $ReleaseSections[0] },
          [ordered]@{ Locale = 'en-US'; Body = $ReleaseSections[1] }
        )
      } else {
        @(
          [ordered]@{ Locale = 'en-US'; Body = $Release.body }
        )
      }
      foreach ($Section in $LocaleSections) {
        $ReleaseNotesDocument = $Section.Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(?:安装|Installation|Downloads?)\s*:?\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip) { $Node }
        }
        # ReleaseNotes
        $Update.CandidateState.Locale += [ordered]@{
          Locale = $Section.Locale
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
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
