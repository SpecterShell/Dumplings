param($Context)

$Page = Invoke-WebRequest -Uri 'https://wimlib.net/'

# Version
$X64Link = @($Page.Links | Where-Object { $_.href -and $_.href.EndsWith('.zip') -and $_.href.Contains('x86_64') -and $_.href -match 'windows' })
if ($X64Link.Count -ne 1) { throw "Expected one Windows x64 zip link, found $($X64Link.Count)." }
$Context.CurrentState.Version = [regex]::Match($X64Link[0].href, 'wimlib-([\d.]+)-windows-x86_64-bin\.zip$').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = Join-Uri 'https://wimlib.net/' $X64Link[0].href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $DateMatch = [regex]::Match($Page.Content, "Current release:\s*wimlib-$([regex]::Escape($Update.CandidateState.Version))\s*\(released\s+([^)]+)\)")
    if ($DateMatch.Success) {
      $Update.CandidateState.ReleaseTime = [datetime]::Parse($DateMatch.Groups[1].Value.Trim(), [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd')
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotes (en-US)
    $News = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/ebiggers/wimlib/HEAD/NEWS.md'
    $SectionMatch = [regex]::Match($News, "(?ms)^##\s+Version\s+$([regex]::Escape($Update.CandidateState.Version))\r?\n(.+?)(?=^##\s+Version\s+|\z)")
    if ($SectionMatch.Success) {
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $SectionMatch.Groups[1].Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/ebiggers/wimlib/blob/HEAD/NEWS.md'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
