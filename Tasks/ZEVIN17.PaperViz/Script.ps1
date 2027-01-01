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
      $ZhLines = [System.Collections.Generic.List[string]]::new()
      $EnLines = [System.Collections.Generic.List[string]]::new()
      $Section = ''
      foreach ($Line in ($Release.body -split "`r?`n")) {
        if ($Line -match '^#{1,6}\s+(.*)$') {
          $Heading = $Matches[1].Trim()
          if ($Heading -match '安装|Installation|Download|Checksums|Assets') {
            $Section = 'skip'
            continue
          } elseif ($Heading -match '[\u4e00-\u9fff]') {
            $Section = 'zh-CN'
          } else {
            $Section = 'en-US'
          }
        }
        if ($Section -eq 'zh-CN') {
          $ZhLines.Add($Line)
        } elseif ($Section -eq 'en-US') {
          $EnLines.Add($Line)
        }
      }

      if ($EnLines.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($EnLines -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      }

      if ($ZhLines.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = ($ZhLines -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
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
