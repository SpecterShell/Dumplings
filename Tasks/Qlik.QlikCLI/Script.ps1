param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -eq 'qlik-Windows-x86_64.zip' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/qlik-oss/qlik-cli/HEAD/CHANGELOG.md'
    $SectionMatch = [regex]::Match($Changelog, "(?ms)^## $([regex]::Escape($Update.CandidateState.Version))\r?\n\r?\n(.*?)(?=\r?\n## |\z)")
    if ($SectionMatch.Success) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $SectionMatch.Groups[1].Value.Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/qlik-oss/qlik-cli/blob/HEAD/CHANGELOG.md#$($Update.CandidateState.Version -replace '\.')"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
