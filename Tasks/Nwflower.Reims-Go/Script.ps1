param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Nwflower/Reims-Go/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('amd64') -and $_.name -match 'windows' -and $_.name -match 'reims-go' -and $_.name -notmatch 'runtime' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      # The English section starts at the <h3 id="en-..."> anchor
      $EnglishTitleNode = $ReleaseNotesObject.SelectSingleNode('./h3[starts-with(@id, "en-")]')
      $Skip = $false
      $SkippedHeadingLevel = 0
      $InEnglish = $false
      $ChineseNodes = @()
      $EnglishNodes = @()
      foreach ($Node in $ReleaseNotesObject.ChildNodes) {
        if ($EnglishTitleNode -and $Node -eq $EnglishTitleNode) { $InEnglish = $true; continue }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '下载|许可证'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and $Node.InnerText.Trim() -notmatch '^中文\s*\|\s*English$') {
          # Chinese trailer sections (e.g. 已知限制) follow the English section and must not leak into en-US
          if ($InEnglish) {
            if ($Node.InnerText -notmatch '[぀-鿿一-鿿]') { $EnglishNodes += $Node }
          } else { $ChineseNodes += $Node }
        }
      }

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ChineseNodes | Get-TextContent | Format-Text
      }

      if ($InEnglish) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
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
