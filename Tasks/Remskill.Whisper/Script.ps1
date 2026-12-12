param($Context)

$Release = Invoke-RestMethod -Uri 'https://whisper.remskill.com/api/releases/latest' -UserAgent $DumplingsBrowserUserAgent

# Version
$Windows = $Release.platforms.'windows-x86_64'
if ($Windows.version -ne $Release.version -or $Release.windowsVersion -ne $Release.version) {
  throw "Whisper Windows platform version $($Windows.version) does not match the feed version $($Release.version)"
}
if ($Windows.url -ne $Release.downloadUrl) {
  throw "Whisper feed downloadUrl $($Release.downloadUrl) does not match the Windows platform url $($Windows.url)"
}
$Context.CurrentState.Version = $Release.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Windows.url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = ([DateTimeOffset]$Release.publishedAt).UtcDateTime

    if (-not [string]::IsNullOrWhiteSpace($Release.notes)) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.notes | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # No ReleaseNotesUrl: the notes are published only in this JSON feed, and whisper.remskill.com has no human-readable changelog page.
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
