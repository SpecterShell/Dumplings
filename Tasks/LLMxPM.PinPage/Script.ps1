# PinPage is a Tauri desktop widget shipped only as a Windows x64 NSIS setup. The updater feed declared in
# src-tauri/tauri.conf.json is the rolling latest.json under GitHub Releases, so it is the version source;
# the feed's own platform URL is already version-qualified by its release tag path and is used as InstallUrl.
# Each release publishes <asset>.sha256 beside the installer, and that published checksum is the authority
# for the installer hash. Notes are Chinese, matching the application's DEFAULT_LOCALE of zh-CN.
$Feed = Invoke-RestMethod -Uri 'https://github.com/LLMxPM/pinpage/releases/latest/download/latest.json'

# Version
$this.CurrentState.Version = [string]$Feed.version
$Version = $this.CurrentState.Version

# Installer
$Platform = $Feed.platforms.'windows-x86_64'
if (-not $Platform -or [string]::IsNullOrWhiteSpace([string]$Platform.url)) {
  throw "latest.json for version $Version has no windows-x86_64 platform url."
}
$InstallerUrl = [string]$Platform.url | ConvertTo-UnescapedUri

# The feed omits the tag, so recover it and the asset name from the version-qualified download path.
$UrlMatch = [regex]::Match($InstallerUrl, '^https://github\.com/LLMxPM/pinpage/releases/download/(?<tag>[^/]+)/(?<file>[^/]+)$')
if (-not $UrlMatch.Success) {
  throw "Unexpected windows-x86_64 installer url: $InstallerUrl"
}
$Tag = $UrlMatch.Groups['tag'].Value
$InstallerName = $UrlMatch.Groups['file'].Value
if ($InstallerName -cnotlike "PinPage_${Version}_x64-setup.exe") {
  throw "Installer asset $InstallerName does not match version $Version."
}

$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

# Publisher checksum
$ChecksumUrl = "$InstallerUrl.sha256"
$Checksums = Invoke-RestMethod -Uri $ChecksumUrl
$ExpectedSha256 = $null
foreach ($Line in ($Checksums -split "`r?`n")) {
  $Match = [regex]::Match($Line.Trim(), '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)$')
  if ($Match.Success -and $Match.Groups['name'].Value -ceq $InstallerName) {
    $ExpectedSha256 = $Match.Groups['hash'].Value.ToLowerInvariant()
  }
}
if (-not $ExpectedSha256) {
  throw "$InstallerName.sha256 has no entry for $InstallerName."
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Verify the download against the publisher's own checksum before manifest generation reuses the cached
    # file for hashing and installer analysis. Kept outside the recoverable blocks: an unverified artifact
    # must stop the run rather than degrade to a warning.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ActualSha256 = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualSha256 -ne $ExpectedSha256) {
      throw "$InstallerName is $ActualSha256 but $InstallerName.sha256 publishes $ExpectedSha256."
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Feed.pub_date | Get-Date -AsUTC
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/LLMxPM/pinpage/releases/tag/$Tag"
      }

      # The feed notes are the release body, whose tail after the pinpage-installation marker is download
      # and code-signing guidance rather than product changes. Keep the change entries before the marker.
      $Notes = [string]$Feed.notes
      $MarkerIndex = $Notes.IndexOf('<!-- pinpage-installation -->', [StringComparison]::Ordinal)
      if ($MarkerIndex -ge 0) {
        $Notes = $Notes.Substring(0, $MarkerIndex)
      }
      $ReleaseNotes = $Notes | Convert-MarkdownToHtml -Extensions 'advanced', 'gfm-pipetables', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        throw "latest.json for version $Version has no change entries left after filtering the installation section."
      }

      # ReleaseNotes (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    $this.Print()
    $this.Write()
  }
  'Changed|Updated' {
    $this.Message()
  }
  'Updated' {
    $this.Submit()
  }
}
