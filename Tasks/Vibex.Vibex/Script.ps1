param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/vibex-ai/vibex/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('-windows-x86_64-nsis.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('-windows-aarch64-nsis.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # The release body repeats itself under an English and a 中文 heading, then lists per-platform downloads.
    $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectNodes('./h1|./h2').Where({ $_.InnerText -eq 'English' }, 'First')
    $ReleaseNotesCNTitleNode = $ReleaseNotesObject.SelectNodes('./h1|./h2').Where({ $_.InnerText -eq '中文' }, 'First')

    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'hr' -and $Node.Name -notmatch '中文'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    if ($ReleaseNotesCNTitleNode) {
      $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode.NextSibling; $Node -and $Node.Name -ne 'hr' -and $Node.Name -notmatch 'English'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
