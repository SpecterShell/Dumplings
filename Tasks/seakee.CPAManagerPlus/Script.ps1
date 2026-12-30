param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/cpamp-hq/cpamp/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$AssetX64 = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('amd64') -and $_.name -match 'windows' }, 'First')[0]
$PrefixX64 = $AssetX64.name | Split-Path -LeafBase
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "$PrefixX64\bin\cpamp.exe" }
    [ordered]@{ RelativeFilePath = "$PrefixX64\bin\cpamp-launcher.exe" }
  )
  InstallerUrl         = $AssetX64.browser_download_url | ConvertTo-UnescapedUri
}
$AssetArm64 = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('arm64') -and $_.name -match 'windows' }, 'First')[0]
$PrefixArm64 = $AssetArm64.name | Split-Path -LeafBase
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "$PrefixArm64\bin\cpamp.exe" }
    [ordered]@{ RelativeFilePath = "$PrefixArm64\bin\cpamp-launcher.exe" }
  )
  InstallerUrl         = $AssetArm64.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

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

  try {
    $ReleaseNotesMarkdown = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/cpamp-hq/cpamp/HEAD/docs/release-notes/v$($TaskUpdate.CandidateState.Version)-en.md" | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ReleaseNotesTitleNode = $ReleaseNotesMarkdown.SelectSingleNode('./h2[1]')
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('.|./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesMarkdown | Get-TextContent | Format-Text
      }
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/cpamp-hq/cpamp/blob/HEAD/docs/release-notes/v$($TaskUpdate.CandidateState.Version)-en.md"
    }
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
  }

  try {
    $ReleaseNotesCNMarkdown = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/cpamp-hq/cpamp/HEAD/docs/release-notes/v$($TaskUpdate.CandidateState.Version)-zh.md" | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ReleaseNotesCNTitleNode = $ReleaseNotesCNMarkdown.SelectSingleNode('./h2[1]')
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNTitleNode.SelectNodes('.|./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNMarkdown | Get-TextContent | Format-Text
      }
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/cpamp-hq/cpamp/blob/HEAD/docs/release-notes/v$($TaskUpdate.CandidateState.Version)-zh.md"
    }
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
