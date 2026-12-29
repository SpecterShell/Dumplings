param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X86Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match 'win32' } -Label 'Windows x86 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X86Asset.browser_download_url | ConvertTo-UnescapedUri
}
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match 'win64' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match 'win-arm64' } -Label 'Windows arm64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $ReleaseBody = $Release.body
      $FormattedNotes = $ReleaseBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ($FormattedNotes.Length -gt 10000 -and $ReleaseBody.IndexOf('### Changes list') -gt 0) {
        $TrimmedBody = $ReleaseBody.Substring(0, $ReleaseBody.IndexOf('### Changes list')).TrimEnd("`r", "`n", '-', ' ')
        if ($ReleaseBody -match '(?m)^.*Full Changelog.*$') {
          $TrimmedBody = "$TrimmedBody`n`n$($Matches[0].Trim())"
        }
        $FormattedNotes = $TrimmedBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $FormattedNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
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
