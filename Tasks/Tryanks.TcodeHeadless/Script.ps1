param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Zip = Select-DumplingsAsset -Assets $Release.assets -Label 'Windows x64 portable zip' -Predicate { $_.name.EndsWith('.zip') -and $_.name.Contains('x64') -and $_.name -match 'windows' -and $_.name -match 'headless' -and $_.name -notmatch 'sha256|asc|debug' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Zip.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      # ReleaseNotes (en-GB)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
    }

    # ReleaseNotesUrl: the tag page serves every locale.
    $Update.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
