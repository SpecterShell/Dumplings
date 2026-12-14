param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name.StartsWith('Regis-Setup-') -and $_.name -match 'x64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows arm64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name.StartsWith('Regis-Setup-') -and $_.name -match 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      # ReleaseNotes (zh-CN); keep the change sections and drop the trailing download tables, SHA-256 code block and usage tips by cutting at the first markdown table row, then removing any dangling section-heading line
      $Body = ($Release.body -split '(?m)^\|')[0].TrimEnd()
      $Lines = $Body -split "\r?\n"
      while ($Lines.Count -and $Lines[-1] -match '^\s*#+\s') { $Lines = $Lines[0..($Lines.Count - 2)] }
      $Body = $Lines -join "`n"
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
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
