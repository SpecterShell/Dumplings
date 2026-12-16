param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/LingCore/WinShun/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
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
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '下载|第一次打开|Download|First launch'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      $ReleaseNotesText = $ReleaseNotesNodes | Get-TextContent | Format-Text
      $ChineseLines = [System.Collections.Generic.List[string]]::new()
      $EnglishLines = [System.Collections.Generic.List[string]]::new()
      foreach ($Line in ($ReleaseNotesText -split '\r?\n')) {
        if ([string]::IsNullOrWhiteSpace($Line)) { continue }
        if ($Line -match '[\p{IsCJKUnifiedIdeographs}]') {
          if ($Line -match '\s+·\s+') {
            $Parts = $Line -split '\s+·\s+', 2
            $ChineseLines.Add($Parts[0].Trim())
            $EnglishLines.Add($Parts[1].Trim())
          } else {
            $ChineseLines.Add($Line.TrimEnd())
          }
        } else {
          $Trimmed = $Line.Trim()
          if ($Trimmed -notmatch '^-\s' -and $Line -match '^\s+') { $Trimmed = '- ' + $Trimmed }
          $EnglishLines.Add($Trimmed)
        }
      }
      if ($ChineseLines.Count) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseLines -join "`n"
        }
      }
      if ($EnglishLines.Count) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishLines -join "`n"
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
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
