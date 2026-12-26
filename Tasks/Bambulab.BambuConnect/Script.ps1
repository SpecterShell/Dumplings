param($Context)

$Feed = Invoke-DumplingsTaskSource
$FeedPrefix = $Context.Config.Source.Options.Uri -replace 'beta\.yml$', ''

# Version
$Context.CurrentState.Version = $Feed.Version

# Installer
$SetupFile = $Feed.Files.Where({ $_.Url -like '*.exe' -and $_.Url.Contains('x64') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $FeedPrefix $SetupFile.Url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    if ($Feed.ReleaseDate) {
      $Update.CandidateState.ReleaseTime = $Feed.ReleaseDate.ToUniversalTime()
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $VersionSlug = 'v' + ($Update.CandidateState.Version -replace '\.', '_')
  foreach ($Entry in @(
      @{ Locale = 'en-US'; Lang = 'en' }
      @{ Locale = 'zh-CN'; Lang = 'zh' }
    )) {
    try {
      $NotesUrl = "https://wiki.bambulab.com/$($Entry.Lang)/software/bambu-connect/releases/$VersionSlug"
      $NotesHtml = (Invoke-WebRequest -Uri $NotesUrl).Content
      $SlotMatch = [regex]::Match($NotesHtml, '(?s)<template slot="contents">(.*?)</template>')
      if ($SlotMatch.Success) {
        $Fragment = $SlotMatch.Groups[1].Value
        $Fragment = $Fragment -replace '(?s)<blockquote>.*?</blockquote>', ''
        $Fragment = $Fragment -replace '(?s)<a class="toc-anchor"[^>]*>.*?</a>', ''
        $Fragment = $Fragment -replace '(?s)<h3[^>]*>.*?</h3>', ''
        $NotesText = $Fragment | ConvertFrom-Html | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($NotesText)) {
          $Update.CandidateState.Locale += [ordered]@{
            Locale = $Entry.Locale
            Key    = 'ReleaseNotes'
            Value  = $NotesText
          }
          $Update.CandidateState.Locale += [ordered]@{
            Locale = $Entry.Locale
            Key    = 'ReleaseNotesUrl'
            Value  = $NotesUrl
          }
        }
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
