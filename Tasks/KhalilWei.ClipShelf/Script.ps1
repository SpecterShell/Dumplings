param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' } -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
