# owlsort.com serves one versionless Windows artifact, and its release-notes page only documents the
# macOS release line: it never mentions Windows and its highest entry is a Mac build. The Windows
# build ships as a Velopack app: Owlsort.dll holds UpdateManager("https://dl.owlsort.com/windows/"),
# and that base URL serves releases.win.json, a structured feed carrying the Windows version and its
# bilingual notes. The feed is the version authority; the installer itself is tracked by ETag and its
# nuspec version must agree with the feed before anything is written. ReleaseTime stays with the
# framework's Last-Modified fallback on the installer URL.
$Feed = Invoke-RestMethod -Uri 'https://dl.owlsort.com/windows/releases.win.json'
$FeedAsset = @($Feed.Assets) | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'OwlsortApp' } | Select-Object -First 1
if (-not $FeedAsset) {
  throw 'The Velopack feed does not list a Full asset for OwlsortApp.'
}
$FeedVersion = [string]$FeedAsset.Version

$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  Scope         = 'user'
  InstallerUrl  = 'https://dl.owlsort.com/windows/Owlsort-win-Setup.exe'
}

$Result = $this.CheckInstallerUpdates(@{
  Validator   = 'ETag'
  ReadVersion = { param($Path) [string](Get-SquirrelInfo -Path $Path).Nuspec.Version }
})

if ($this.CurrentState.Version -ne $FeedVersion) {
  throw "The Velopack feed reports $FeedVersion but the installer carries $($this.CurrentState.Version)."
}

if ($Result.NeedsMetadata) {
  try {
    $Artifact = @($Result.Artifacts)[0]
    if (-not $Artifact.Path -or -not (Test-Path -LiteralPath $Artifact.Path)) {
      throw 'The downloaded installer is no longer available to read its release notes from.'
    }

    # The publisher writes the nuspec notes in two languages: Chinese first, then English, split by a
    # horizontal rule. Keep each half for its own locale document.
    $Nuspec = (Get-SquirrelInfo -Path $Artifact.Path).Nuspec
    $Sections = ([string]$Nuspec.ReleaseNotes) -split '(?m)^\s*(?:---+|\*\*\*+|<hr ?/?>)\s*$'
    if ($Sections.Count -lt 2) { $Sections = @($Nuspec.ReleaseNotesHtml -split '(?i)<hr ?/?>') }
    if ($Sections.Count -lt 2) { throw 'The embedded release notes are not split into Chinese and English sections.' }

    $ZhNotes = $Sections[0].Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak' | Get-TextContent | Format-Text
    $EnNotes = ($Sections[1..($Sections.Count - 1)] -join "`n").Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak' | Get-TextContent | Format-Text

    if ([string]::IsNullOrWhiteSpace($EnNotes)) { throw 'The embedded English release notes are empty.' }
    $this.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $EnNotes
    }

    if (-not [string]::IsNullOrWhiteSpace($ZhNotes)) {
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ZhNotes
      }
    }
  } catch {
    $_ | Out-Host
    $this.Log($_, 'Warning')
  }
}

$this.CompleteInstallerUpdates($Result)
