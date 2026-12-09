param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Cookieboty/nomi-ai/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# `Nomi-Setup-*.exe` is the Go build the update feeds publish; `Nomi-Electron-Setup-*.exe`
# is the legacy Electron build and writes the same uninstall key.
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name -eq "Nomi-Setup-$($Context.CurrentState.Version).exe" }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $EnglishTitleNode = $ReleaseNotesObject.SelectSingleNode('./h2[contains(text(), "English")]')
      if ($EnglishTitleNode) {
        # ReleaseNotes (zh-CN)
        $ChineseNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node -ne $EnglishTitleNode; $Node = $Node.NextSibling) { $Node }
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseNodes | Get-TextContent | Format-Text
        }
        # ReleaseNotes (en-US)
        $EnglishNodes = for ($Node = $EnglishTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) { $Node }
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishNodes | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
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
