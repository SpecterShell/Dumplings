param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match 'win-x64\.exe$' } -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ZhBlocks = [System.Collections.Generic.List[string]]::new()
      $EnBlocks = [System.Collections.Generic.List[string]]::new()
      $Blocks = $Release.body -split '(?m)^\s*---\s*$'
      foreach ($Block in $Blocks) {
        $KeptLines = [System.Collections.Generic.List[string]]::new()
        $Skip = $false
        foreach ($Line in ($Block -split "`r?`n")) {
          if ($Line -match '^#{1,6}\s+(.*)$') {
            $Heading = $Matches[1].Trim()
            if ($Heading -match '安装|Installation|Download|Checksums|Assets') {
              $Skip = $true
              continue
            }
            $Skip = $false
          } elseif ($Line -match '^\s*(?:\*\*让\s*AI|\*\*Install\s+with\s+AI|也可以在下方下载|For manual installation|\[(?:使用指南|User guide)\])') {
            $Skip = $true
            continue
          }
          if (-not $Skip) {
            $KeptLines.Add($Line)
          }
        }
        $Trimmed = ($KeptLines -join "`n").Trim()
        if ([string]::IsNullOrWhiteSpace($Trimmed)) { continue }
        $CjkCount = ([regex]::Matches($Trimmed, '[\u4e00-\u9fff]')).Count
        $AsciiCount = ([regex]::Matches($Trimmed, '[A-Za-z]')).Count
        if ($CjkCount -gt 0 -and ($CjkCount / [Math]::Max(1, $CjkCount + $AsciiCount)) -ge 0.15) {
          $ZhBlocks.Add($Trimmed)
        } else {
          $EnBlocks.Add($Trimmed)
        }
      }

      if ($EnBlocks.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($EnBlocks -join "`n`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      }

      if ($ZhBlocks.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = ($ZhBlocks -join "`n`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
