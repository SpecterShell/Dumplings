param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/anefzaoui/misterdownloadmanager/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('-setup-x86.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('-setup.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('-setup-arm64.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotes = $ReleaseNotesObject | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $SummaryNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node.Name -notmatch '^h[2-3]$'; $Node = $Node.NextSibling) {
          if ($Node.InnerText -notmatch '-extension-chromium\.zip') { $Node }
        }
        $ReleaseNotes = $SummaryNodes | Get-TextContent | Format-Text
      }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (en-GB)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-GB'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-GB)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://misterdownloadmanager.com/zh-hans/news.html'
    }

    $ReleaseNotesDocument = Invoke-WebRequest -Uri $ReleaseNotesUrl | Read-ResponseContent | ConvertFrom-Html
    $ReleaseNotesNode = $ReleaseNotesDocument.SelectSingleNode("//section[@class='release' and contains(@id, 'v$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesNode.SelectSingleNode('./h2').NextSibling; $Node -and -not ($Node.Name -eq 'h3' -and $Node.Id -eq 'every-change-in-detail'); $Node = $Node.NextSibling) { $Node }
      $ReleaseNotesZh = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotesZh.Length -gt 10000) {
        $SummaryZhNodes = for ($Node = $ReleaseNotesNode.SelectSingleNode('./h2').NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
        $ReleaseNotesZh = $SummaryZhNodes | Get-TextContent | Format-Text
      }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesZh)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesZh
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + $ReleaseNotesNode.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
