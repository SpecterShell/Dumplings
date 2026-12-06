param($Context)

$Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/LingyiChen-AI/huiyi/releases/latest'

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -notmatch 'Portable|Android' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Release.published_at.ToUniversalTime()
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
        $ReleaseNotesHtml = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesHtml.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(下载|完整改动|完整对比|Downloads?|Checksums?|Hash|SHA-?256|Android|安卓)\b'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip -and $Node.Name -ne '#text') { $Node }
        }

        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      }

      # ReleaseNotesUrl (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $Release.html_url
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
