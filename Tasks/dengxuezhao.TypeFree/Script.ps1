param($Context)

$DownloadPage = 'https://typefree.xuezhao.space/'
$Page = Invoke-WebRequest -Uri $DownloadPage
$InstallerHref = @($Page.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href.Contains('x64') -and $_.href -match 'Windows' -and $_.href -match 'Setup' -and $_.href -notmatch 'portable|update' })[0].href
$InstallerUrl = Join-Uri $DownloadPage $InstallerHref

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'TypeFree-Windows-(\d+(?:\.\d+)+)-win-x64-Setup\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $Release = Invoke-GitHubApi -Uri "https://api.github.com/repos/dengxuezhao/TypeFree/releases/tags/v$($Update.CandidateState.Version)"

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '安装包校验|下载|Checksums?|SHA-256'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        } elseif ($Node.Name -eq 'hr') {
          $Next = $Node.NextSibling
          while ($Next -and $Next.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($Next.InnerText)) { $Next = $Next.NextSibling }
          if ($Next -and $Next.Name -match '^h[1-6]$' -and $Next.InnerText -match '安装包校验|下载|Checksums?|SHA-256') {
            $Skip = $true
            $SkippedHeadingLevel = 1
          }
        }
        if (-not $Skip) { $Node }
      }
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
