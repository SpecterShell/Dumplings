param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/AoharuCat/Closure/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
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
      $ReleaseNotesENStart = $ReleaseNotesObject.SelectSingleNode('./h3[normalize-space(.)="New Features"]')
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node -ne $ReleaseNotesENStart; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '安装包|首次安装|安装与升级|首次运行|交流|下载|校验'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'p' -and $Node.InnerText -match '多平台安装包与首次运行指南|SHA256SUMS')) { $Node }
      }
      $ReleaseNotesCN = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesCN)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesCN
        }
      }

      if ($ReleaseNotesENStart) {
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesENNodes = for ($Node = $ReleaseNotesENStart; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '安装包|首次安装|安装与升级|首次运行|交流|下载|校验|Downloads?|Install(?:ation)?|Checksums?'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip) { $Node }
        }
        $ReleaseNotesEN = $ReleaseNotesENNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesEN)) {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesEN
          }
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
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
