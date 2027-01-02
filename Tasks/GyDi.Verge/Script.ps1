param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Verge-windows-x86_64-setup\.exe$' -Label 'Windows x64 Inno installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^Verge-windows-arm64-setup\.exe$' -Label 'Windows arm64 Inno installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $SectionLocale = 'bilingual'
      $EnParts = [System.Collections.Generic.List[string]]::new()
      $ZhParts = [System.Collections.Generic.List[string]]::new()

      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq '#text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          $HeadingText = ($Node | Get-TextContent | Format-Text)
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $HeadingText -match '(?i)(?:Downloads?|Install(?:ation)?|Checksums?|SHA-?256|Hash(?:es)?|\u4E0B\u8F7D|\u5B89\u88C5|\u6821\u9A8C)'
            if ($Skip) {
              $SkippedHeadingLevel = $HeadingLevel
              continue
            }
          }
          if ($Skip) { continue }
          if ($HeadingText -match '[\u4E00-\u9FFF]' -and $HeadingText -match '\s*/\s*') {
            $SectionLocale = 'bilingual'
            foreach ($Segment in ($HeadingText -split '\s*/\s*')) {
              $Trimmed = $Segment.Trim()
              if (-not $Trimmed) { continue }
              if ($Trimmed -match '[\u4E00-\u9FFF]') { $ZhParts.Add($Trimmed) } else { $EnParts.Add($Trimmed) }
            }
          } elseif ($HeadingText -match '[\u4E00-\u9FFF]') {
            $SectionLocale = 'zh-CN'
            $ZhParts.Add($HeadingText)
          } else {
            $SectionLocale = 'en-US'
            $EnParts.Add($HeadingText)
          }
          continue
        }
        if ($Skip) { continue }
        $NodeText = ($Node | Get-TextContent | Format-Text)
        if ([string]::IsNullOrWhiteSpace($NodeText)) { continue }
        if ($SectionLocale -eq 'zh-CN') {
          $ZhParts.Add($NodeText)
        } elseif ($SectionLocale -eq 'en-US') {
          $EnParts.Add($NodeText)
        } elseif ($NodeText -match '[\u4E00-\u9FFF]') {
          $ZhParts.Add($NodeText)
        } else {
          $EnParts.Add($NodeText)
        }
      }

      $EnReleaseNotes = ($EnParts -join "`n") | Format-Text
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

      $ZhReleaseNotes = ($ZhParts -join "`n") | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ZhReleaseNotes)) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhReleaseNotes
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
