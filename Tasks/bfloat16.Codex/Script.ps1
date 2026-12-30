param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match 'x86_64-pc-windows-msvc' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = (@($Archive.Entries | Where-Object { $_.FullName -match 'bin/codex\.exe$' })[0].FullName -replace '/', '\') })
  $Archive.Dispose()

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/bfloat16/codex/HEAD/changelog.md'
    $EscapedVersion = [regex]::Escape($Update.CandidateState.Version)
    if ($Changelog -match "(?ms)^##\s+$EscapedVersion\b[^\r\n]*\r?\n(.+?)(?=^##\s+|\z)") {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Matches[1].Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
      $Anchor = (($Matches[0] -split "\r?\n")[0] -replace '^##\s+', '').ToLowerInvariant() -replace '[^a-z0-9\s-]', '' -replace '\s+', '-'
      # ReleaseNotesUrl (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/bfloat16/codex/blob/HEAD/changelog.md#$Anchor"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog section for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
