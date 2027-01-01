param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/GopeedLab/gopeed/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name -match 'web' -and $_.name.Contains('386') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\gopeed.exe"
      PortableCommandAlias = 'gopeed'
    }
  )
}
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name -match 'web' -and $_.name.Contains('amd64') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\gopeed.exe"
      PortableCommandAlias = 'gopeed'
    }
  )
}
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name -match 'web' -and $_.name.Contains('arm64') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\gopeed.exe"
      PortableCommandAlias = 'gopeed'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

      $FilterSection = {
        param($StartNode, [bool]$StopAtH1, [string]$SkipPattern)
        $Skip = $false
        for ($Node = $StartNode.NextSibling; $Node -and (-not $StopAtH1 -or $Node.Name -ne 'h1'); $Node = $Node.NextSibling) {
          if ($Node.Name -eq 'h2') {
            $Skip = [bool]($SkipPattern -and $Node.InnerText -match $SkipPattern)
          }
          if (-not $Skip) { $Node }
        }
      }

      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("./h1[contains(text(), 'Changes') or contains(text(), 'Release notes')]")
      if ($ReleaseNotesTitleNode) {
        $EnText = (& $FilterSection $ReleaseNotesTitleNode $true '') | Get-TextContent | Format-Text
        if ($EnText.Length -gt 10000) {
          $EnText = (& $FilterSection $ReleaseNotesTitleNode $true 'Tests|Documentation|CI/CD|Internationalization') | Get-TextContent | Format-Text
        }
        if ($EnText.Length -gt 10000) {
          $EnText = (& $FilterSection $ReleaseNotesTitleNode $true 'Bug Fixes|Tests|Documentation|CI/CD|Internationalization') | Get-TextContent | Format-Text
        }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnText
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }

      $ReleaseNotesCNTitleNode = $ReleaseNotesObject.SelectSingleNode("./h1[contains(text(), '$([char]0x66F4)$([char]0x65B0)$([char]0x65E5)$([char]0x5FD7)')]")
      if ($ReleaseNotesCNTitleNode) {
        $ZhText = (& $FilterSection $ReleaseNotesCNTitleNode $false '') | Get-TextContent | Format-Text
        if ($ZhText.Length -gt 10000) {
          $ZhText = (& $FilterSection $ReleaseNotesCNTitleNode $false '\u6D4B\u8BD5|\u6587\u6863|\u6301\u7EED\u96C6\u6210|\u56FD\u9645\u5316') | Get-TextContent | Format-Text
        }
        if ($ZhText.Length -gt 10000) {
          $ZhText = (& $FilterSection $ReleaseNotesCNTitleNode $false '\u95EE\u9898\u4FEE\u590D|\u6D4B\u8BD5|\u6587\u6863|\u6301\u7EED\u96C6\u6210|\u56FD\u9645\u5316') | Get-TextContent | Format-Text
        }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhText
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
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
