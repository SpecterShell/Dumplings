param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 setup' -Predicate { $_.name.EndsWith('-setup.exe') -and $_.name -match 'windows-x86_64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      # ReleaseNotes (en-US)
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h2' -and $Node.InnerText.Trim() -in 'Downloads', 'Verification and limits') { break }
        $Node
      }
      $Notes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($Notes) {
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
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
