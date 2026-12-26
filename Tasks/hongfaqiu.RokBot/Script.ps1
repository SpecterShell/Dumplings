param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^RokBot-win-x64-v[\d.]+-setup\.exe$' -Label 'x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

      $ReleaseNotesTitleNode = $ReleaseNotesDocument.SelectNodes('./h3[contains(., "Release Notes")]')
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'h3', 'hr'); $Node = $Node.NextSibling) { $Node }
        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }

      $ReleaseNotesCNTitleNode = $ReleaseNotesDocument.SelectNodes('./h3[contains(., "更新说明")]')
      if ($ReleaseNotesCNTitleNode) {
        $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode[0].NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'h3', 'hr'); $Node = $Node.NextSibling) { $Node }
        $ReleaseNotesCN = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesCN)) {
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesCN
          }
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
