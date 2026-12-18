param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 CLI' -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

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
    $NotesPath = "docs/release/release-notes-$($Context.CurrentState.Version).md"
    $Markdown = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/grauwen/utl-x/HEAD/$NotesPath"
    $Document = $Markdown | Convert-MarkdownToHtml -Extensions 'advanced', 'pipetables', 'emojis'
    $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -eq 'h1') { continue }
      if ($Node.Name -eq 'p' -and $Node.InnerText -match '^\s*Released\s+\d{4}-\d{2}-\d{2}\.') { continue }
      $Node
    }
    # ReleaseNotes (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Nodes | Get-TextContent | Format-Text
    }
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/grauwen/utl-x/blob/HEAD/$NotesPath"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
