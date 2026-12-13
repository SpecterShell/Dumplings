param($Context)


$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Yoan98/Ncurator/releases?per_page=100'
$VersionedReleases = foreach ($Release in $Object1) {
  if (-not $Release.draft -and -not $Release.prerelease -and $Release.tag_name -match '^windows-v(?<Version>\d+(?:\.\d+)*)$') {
    [pscustomobject]@{
      Release = $Release
      Version = [ChunkVersion]$Matches.Version
    }
  }
}
if (-not $VersionedReleases) {
  throw 'No Windows release was found in the repository.'
}

$Object2 = ($VersionedReleases | Sort-Object -Property Version -Bottom 1).Release

# Version
$Context.CurrentState.Version = $Object2.tag_name -replace '^windows-v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Windows' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    function Get-ReleaseNotesSection {
      param(
        [string]$Uri,
        [string]$Version
      )

      $Document = Invoke-WebRequest -Uri $Uri -UserAgent $DumplingsBrowserUserAgent | ConvertFrom-Html
      $ReleaseNotesNode = $Document.SelectSingleNode("//article[contains(@class, 'changelog-entry') and .//h3[@class = 'changelog-version' and normalize-space(.) = 'v$Version'] and .//span[contains(@class, 'changelog-platform-tag') and normalize-space(.) = 'Windows']]/div[@class = 'changelog-groups']")
      if (-not $ReleaseNotesNode) {
        $Language = if ($Uri.Contains('/zh/')) { '中文' } else { 'English' }
        $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $ReleaseNotesNode = $ReleaseNotesObject.SelectSingleNode("./h2[normalize-space(.)='$Language']/following-sibling::*[1][self::ul]")
        if ($ReleaseNotesNode) { $ReleaseNotesNode | Get-TextContent | Format-Text }
        return
      }

      # The list markers are decorative spans and would split every item across two lines.
      $ReleaseNotesNode.SelectNodes('.//span[contains(@class, "changelog-item-mark")]').ForEach({ $_.Remove() })

      $ReleaseNotesNode | Get-TextContent | Format-Text
    }

    try {
      $ReleaseNotes = Get-ReleaseNotesSection -Uri 'https://www.ncurator.com/en/changelog' -Version $Context.CurrentState.Version
      if ($ReleaseNotes) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $ReleaseNotes = Get-ReleaseNotesSection -Uri 'https://www.guanzhangai.cn/zh/changelog' -Version $Context.CurrentState.Version
      if ($ReleaseNotes) {
        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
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
