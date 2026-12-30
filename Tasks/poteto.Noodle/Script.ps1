param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -eq 'noodle_windows_amd64.zip' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -eq 'noodle_windows_arm64.zip' } -Label 'Windows arm64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # ReleaseTime
  $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

  try {
    $Changelog = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/poteto/noodle/v$($Update.CandidateState.Version)/CHANGELOG.md"
    if ($Changelog -match "(?ms)^## \[$([regex]::Escape($Update.CandidateState.Version))\][^\r\n]*\r?\n(.*?)(?=^## \[|\z)") {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Matches[1].Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog section found for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $Release.html_url
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
