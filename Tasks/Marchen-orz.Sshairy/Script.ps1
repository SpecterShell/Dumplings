param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Marchen-orz/Sshairy/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotes
    if ($Object1.body -match '(?s)<!-- zh -->(.*?)<!-- /zh -->') {
      $ReleaseNotesObject = $Matches[1] | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $DownloadTitleNode = $ReleaseNotesObject.SelectNodes('./h2').Where({ $_.InnerText -match '^(下载|Downloads)$' }, 'First')
      if ($DownloadTitleNode) {
        $Node = $DownloadTitleNode[0]
        while ($Node) { $NextNode = $Node.NextSibling; $Node.Remove(); $Node = $NextNode }
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    }
    if ($Object1.body -match '(?s)<!-- en -->(.*?)<!-- /en -->') {
      $ReleaseNotesObject = $Matches[1] | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $DownloadTitleNode = $ReleaseNotesObject.SelectNodes('./h2').Where({ $_.InnerText -match '^(下载|Downloads)$' }, 'First')
      if ($DownloadTitleNode) {
        $Node = $DownloadTitleNode[0]
        while ($Node) { $NextNode = $Node.NextSibling; $Node.Remove(); $Node = $NextNode }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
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


