param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' -and $_.name -notmatch 'online|debug|portable|update' } -Label 'x64 NSIS installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -eq 'release-notes.json' } -Label 'release-notes.json'
    $ReleaseNotesObject = Invoke-RestMethod -Uri ($ReleaseNotesAsset.browser_download_url | ConvertTo-UnescapedUri)

    if ($ReleaseNotesObject.locales.zh) {
      # ReleaseNotes (zh-CN)
      $ZhMarkdown = @($ReleaseNotesObject.locales.zh.title, ($ReleaseNotesObject.locales.zh.highlights | ConvertTo-UnorderedList)) -join "`n`n"
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ZhMarkdown | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    }

    if ($ReleaseNotesObject.locales.en) {
      # ReleaseNotes (en-US)
      $EnMarkdown = @($ReleaseNotesObject.locales.en.title, ($ReleaseNotesObject.locales.en.highlights | ConvertTo-UnorderedList)) -join "`n`n"
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $EnMarkdown | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
