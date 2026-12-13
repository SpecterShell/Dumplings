param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 CLI' -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $NotesPath = "docs/release/release-notes-$($Context.CurrentState.Version).md"
    $Markdown = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/grauwen/utl-x/HEAD/$NotesPath"
    $Document = $Markdown | Convert-MarkdownToHtml -Extensions 'advanced', 'pipetables', 'emojis', 'hardlinebreak'
    $Start = $Document.SelectSingleNode('//h2[contains(text(), "behaviour changes")]')
    if (-not $Start) { $Start = $Document.SelectSingleNode('//h2') }
    if ($Start) {
      $Nodes = for ($Node = $Start; $Node; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotes'
        Value = $Nodes | Get-TextContent | Format-Text
      }
      $Update.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = "https://github.com/grauwen/utl-x/blob/HEAD/$NotesPath"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release-note heading found in $NotesPath, so ReleaseNotes is left unset."
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
