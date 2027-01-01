param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/DEEIX-AI/Winc/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  Scope         = 'user'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('windows') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name.Contains('windows') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Section = 'en'
      $ReleaseNotesEnNodes = [System.Collections.Generic.List[object]]::new()
      $ReleaseNotesZhNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          if ($Node.InnerText -match 'Download|\u4e0b\u8f7d') {
            $Section = 'skip'
          } elseif ($Node.InnerText -match '[\u4e00-\u9fff]') {
            $Section = 'zh'
          } elseif ($Section -eq 'skip') {
            $Section = 'skip'
          }
        }
        if ($Section -eq 'en') {
          $ReleaseNotesEnNodes.Add($Node)
        } elseif ($Section -eq 'zh') {
          $ReleaseNotesZhNodes.Add($Node)
        }
      }

      $EnText = if ($ReleaseNotesEnNodes.Count -gt 0) { $ReleaseNotesEnNodes | Get-TextContent | Format-Text } else { '' }
      if ($EnText.Length -gt 10000) {
        $Cut = $EnText.LastIndexOf("`n", 9990)
        $EnText = if ($Cut -gt 0) { $EnText.Substring(0, $Cut).TrimEnd() } else { $EnText.Substring(0, 9990).TrimEnd() }
      }
      if (-not [string]::IsNullOrWhiteSpace($EnText)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnText
        }
      }

      $ZhText = if ($ReleaseNotesZhNodes.Count -gt 0) { $ReleaseNotesZhNodes | Get-TextContent | Format-Text } else { '' }
      if ($ZhText.Length -gt 10000) {
        $Cut = $ZhText.LastIndexOf("`n", 9990)
        $ZhText = if ($Cut -gt 0) { $ZhText.Substring(0, $Cut).TrimEnd() } else { $ZhText.Substring(0, 9990).TrimEnd() }
      }
      if (-not [string]::IsNullOrWhiteSpace($ZhText)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhText
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
