param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'amd64' -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'arm64' -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode('./h3[contains(., "English")]')
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'h3', 'hr'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ChangelogUrl = 'https://github.com/caichangqing1120/markstack/blob/HEAD/CHANGELOG.md'

    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ChangelogUrl
    }

    $ChangelogObject = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/caichangqing1120/markstack/HEAD/CHANGELOG.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ChangelogTitleNode = $ChangelogObject.SelectSingleNode("/h2[normalize-space(.)='v$($Update.CandidateState.Version)']")
    if ($ChangelogTitleNode) {
      $ChangelogSectionNodes = for ($Node = $ChangelogTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      $ReleaseNotesCNTitleNode = $ChangelogSectionNodes.Where({ $_.Name -match '^h\d$' -and $_.InnerText -match '[\u4e00-\u9fff]' }, 'First')
      if ($ReleaseNotesCNTitleNode) {
        $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2' -and -not ($Node.Name -match '^h\d$' -and $Node.InnerText -match 'English'); $Node = $Node.NextSibling) {
          if ($Node.Name -eq '#text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
          $Node
        }

        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $ChangelogUrl + '#v' + ($Update.CandidateState.Version -replace '[^a-zA-Z0-9]', '')
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Chinese release-notes section for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No CHANGELOG.md entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
