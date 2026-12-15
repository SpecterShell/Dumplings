param($Context)

$Object1 = (Invoke-GitHubApi -Uri 'https://api.github.com/repos/ccch1mneyyy/dsh-TUI/releases').Where({ -not $_.draft -and -not $_.prerelease -and $_.tag_name -match '^v\d+\.\d+\.\d+$' }) | Sort-Object -Property { [ChunkVersion]($_.tag_name -replace '^v') } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name -eq 'dsh-tui-setup-win-x64.exe' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if ($Object1.body -match '[\p{IsCJKUnifiedIdeographs}]' -and $Object1.body -notmatch '^\s*## 安装\s') {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h2' -and $Node.InnerText -match "^(安装|What's Changed|New Contributors)$") { $Skip = $true }
        if (-not $Skip -or ($Node.Name -eq 'p' -and $Node.InnerText -match '^Full Changelog:')) { $Node }
      }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $ReleaseNotes = $ReleaseNotesObject.SelectSingleNode('./p') | Get-TextContent | Format-Text
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState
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
