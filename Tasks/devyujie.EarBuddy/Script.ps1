param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup-\d' -and $_.name -notmatch 'portable|update|debug' }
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
      # ReleaseNotes (zh-CN, en-US)
      $Sections = $Release.body -split '(?m)^(?=### [^\p{IsCJKUnifiedIdeographs}])', 2
      foreach ($Index in 0..($Sections.Count - 1)) {
        $Update.CandidateState.Locale += [ordered]@{
          Locale = if ($Sections[$Index] -match '[\p{IsCJKUnifiedIdeographs}]') { 'zh-CN' } else { 'en-US' }
          Key    = 'ReleaseNotes'
          Value  = ($Sections[$Index] -replace '(?m)^### .+\r?$', '') | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
    }

    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
