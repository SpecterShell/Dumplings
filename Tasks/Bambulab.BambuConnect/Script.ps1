param($Context)

$DownloadPage = 'https://wiki.bambulab.com/en/software/bambu-connect'
$Response = Invoke-WebRequest -Uri $DownloadPage
$Links = @($Response.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href.Contains('x64') -and $_.href -match 'bambu-connect-v' })
if ($Links.Count -ne 1) {
  throw "Expected one Bambu Connect Windows x64 installer link, found $($Links.Count)."
}

$InstallerUrl = Join-Uri $DownloadPage $Links[0].href | ConvertTo-UnescapedUri
$VersionMatch = [regex]::Match($InstallerUrl, 'bambu-connect-v([0-9]+(?:\.[0-9]+)+(?:-[A-Za-z0-9.]+)?)-win32-x64\.exe')
if (-not $VersionMatch.Success) {
  throw "Failed to extract version from installer URL '$InstallerUrl'."
}

# Version
$Context.CurrentState.Version = $VersionMatch.Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $HeadResponse = Invoke-WebRequest -Uri $InstallerUrl -Method Head
    $LastModified = $HeadResponse.Headers['Last-Modified']
    if ($LastModified) {
      $Update.CandidateState.ReleaseTime = [datetimeoffset]::Parse(($LastModified | Select-Object -First 1), [System.Globalization.CultureInfo]::InvariantCulture).UtcDateTime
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
