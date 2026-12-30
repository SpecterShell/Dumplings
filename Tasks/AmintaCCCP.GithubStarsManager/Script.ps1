param($Context)

$Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/AmintaCCCP/GithubStarsManager/releases/latest'

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -notmatch 'arm64' } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -match 'arm64' } -Label 'Windows arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ZhLines = [System.Collections.Generic.List[string]]::new()
      $EnLines = [System.Collections.Generic.List[string]]::new()
      $Mode = 'auto'
      foreach ($Node in $ReleaseNotesObject.ChildNodes) {
        if ($Node.Name -eq '#text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
        if ($Node.Name -eq 'hr') { $Mode = 'auto'; continue }
        if ($Node.Name -eq 'h1') { continue }
        if ($Node.Name -eq 'h2' -and $Node.InnerText -match 'Downloads|下载') { break }

        if ($Node.Name -in @('h2', 'h3', 'h4')) {
          $Mode = 'auto'
          $Text = $Node | Get-TextContent | Format-Text
          if ($Text -match '^(.+?)\s+/\s+(.+)$') {
            $ZhLines.Add($Matches[1].Trim())
            $EnLines.Add($Matches[2].Trim())
          } elseif ($Text -match '[\u4e00-\u9fff]') {
            $ZhLines.Add($Text)
          } else {
            $EnLines.Add($Text)
          }
          continue
        }

        if ($Node.Name -eq 'p') {
          $Text = $Node | Get-TextContent | Format-Text
          if ($Text -match '^(?:中文|ZH)\s*[：:]\s*$') { $Mode = 'zh'; continue }
          if ($Text -match '^(?:English|EN)\s*[：:]\s*$') { $Mode = 'en'; continue }
          if ($Mode -eq 'zh') {
            $ZhLines.Add($Text)
          } elseif ($Mode -eq 'en') {
            $EnLines.Add($Text)
          } else {
            $Cjk = ([regex]::Matches($Text, '[\u4e00-\u9fff]')).Count
            $Lat = ([regex]::Matches($Text, '[A-Za-z]')).Count
            if ($Cjk -gt 0 -and ($Cjk * 3 -ge $Lat)) {
              $ZhLines.Add($Text)
            } else {
              $EnLines.Add($Text)
            }
          }
          continue
        }

        if ($Node.Name -eq 'ul' -or $Node.Name -eq 'ol') {
          foreach ($Li in $Node.SelectNodes('./li')) {
            $LiText = $Li | Get-TextContent | Format-Text
            if ($LiText -match '^(?s)(?:-\s*)?ZH\s*[：:]\s*(.+)$') {
              $ZhLines.Add($Matches[1].Trim())
            } elseif ($LiText -match '^(?s)(?:-\s*)?EN\s*[：:]\s*(.+)$') {
              $EnLines.Add($Matches[1].Trim())
            } elseif ($Mode -eq 'zh') {
              $ZhLines.Add($LiText)
            } elseif ($Mode -eq 'en') {
              $EnLines.Add($LiText)
            } else {
              $Cjk = ([regex]::Matches($LiText, '[\u4e00-\u9fff]')).Count
              $Lat = ([regex]::Matches($LiText, '[A-Za-z]')).Count
              if ($Cjk -gt 0 -and ($Cjk * 3 -ge $Lat)) {
                $ZhLines.Add($LiText)
              } else {
                $EnLines.Add($LiText)
              }
            }
          }
          continue
        }
      }

      $EnNotes = $EnLines | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($EnNotes)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }

      $ZhNotes = $ZhLines | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ZhNotes)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
