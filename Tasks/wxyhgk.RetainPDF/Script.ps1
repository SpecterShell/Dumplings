param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/wxyhgk/retain-pdf/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ZhLines = [System.Collections.Generic.List[string]]::new()
      $EnLines = [System.Collections.Generic.List[string]]::new()

      foreach ($Node in $ReleaseNotesObject.ChildNodes) {
        if ($Node.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }

        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '下载|Downloads?|SHA-256|校验|Checksums?'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
          if ($Skip) { continue }

          $HeadingText = $Node | Get-TextContent | Format-Text
          if ($HeadingText -match '^(.+?)\s+/\s+(.+)$') {
            $LeftHeading = $Matches[1].Trim()
            $RightHeading = $Matches[2].Trim()
            if ($LeftHeading -match '\p{IsCJKUnifiedIdeographs}' -and $RightHeading -match '[A-Za-z]') {
              $ZhLines.Add($LeftHeading)
              $EnLines.Add($RightHeading)
              continue
            }
          }
          $CjkCount = [regex]::Matches($HeadingText, '\p{IsCJKUnifiedIdeographs}').Count
          $LatinCount = [regex]::Matches($HeadingText, '[A-Za-z]').Count
          if ($CjkCount -gt 0 -and ($LatinCount -eq 0 -or ($CjkCount * 3) -ge $LatinCount)) {
            $ZhLines.Add($HeadingText)
          } elseif ($LatinCount -gt 0) {
            $EnLines.Add($HeadingText)
          }
          continue
        }

        if ($Skip) { continue }
        if ($Node.Name -eq 'table' -and $Node.InnerText -match '\.(?:exe|dmg|deb|rpm|zip|AppImage)\b|安装包|Installer|下载|Download') { continue }

        if ($Node.Name -in @('ul', 'ol')) {
          foreach ($Item in $Node.SelectNodes('./li')) {
            $ItemText = $Item | Get-TextContent | Format-Text
            if ([string]::IsNullOrWhiteSpace($ItemText) -or $ItemText -match 'SHA256SUMS\.txt|latest\*\.yml|\.blockmap') { continue }
            $CjkCount = [regex]::Matches($ItemText, '\p{IsCJKUnifiedIdeographs}').Count
            $LatinCount = [regex]::Matches($ItemText, '[A-Za-z]').Count
            if ($CjkCount -gt 0 -and ($LatinCount -eq 0 -or ($CjkCount * 3) -ge $LatinCount)) {
              $ZhLines.Add($ItemText)
            } elseif ($LatinCount -gt 0) {
              $EnLines.Add($ItemText)
            }
          }
          continue
        }

        $NodeText = $Node | Get-TextContent | Format-Text
        if ([string]::IsNullOrWhiteSpace($NodeText) -or $NodeText -match 'SHA256SUMS\.txt|latest\*\.yml|\.blockmap') { continue }
        $CjkCount = [regex]::Matches($NodeText, '\p{IsCJKUnifiedIdeographs}').Count
        $LatinCount = [regex]::Matches($NodeText, '[A-Za-z]').Count
        if ($CjkCount -gt 0 -and ($LatinCount -eq 0 -or ($CjkCount * 3) -ge $LatinCount)) {
          $ZhLines.Add($NodeText)
        } elseif ($LatinCount -gt 0) {
          $EnLines.Add($NodeText)
        }
      }

      if ($ZhLines.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = ($ZhLines -join "`n") | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }

      if ($EnLines.Count -gt 0) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($EnLines -join "`n") | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
