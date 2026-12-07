param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/NanmiCoder/cc-haha/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode('./details[contains(./summary, "English")]/h1[1]')
      $ReleaseNotesCNTitleNode = $ReleaseNotesObject.SelectSingleNode('./h1[1]')
      if ($ReleaseNotesTitleNode -and $ReleaseNotesCNTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'hr') -and -not ($Node.Name -in @('h1', 'h2') -and $Node.InnerText -match 'Installation'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }

        $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'hr') -and -not ($Node.Name -in @('h1', 'h2') -and $Node.InnerText -match '安装'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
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
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
