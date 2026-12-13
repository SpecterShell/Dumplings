param($Context)

$Release = Invoke-WebRequest -Uri 'https://rustedit.dev/downloads/release.json' | Read-ResponseContent | ConvertFrom-Json

# Version
$X64Asset = Select-DumplingsAsset -Assets $Release.apps -Predicate { $_.app -eq 'gui' -and $_.os -eq 'windows' -and $_.arch -eq 'x86_64' -and $_.kind -eq 'exe' } -NameProperty 'file' -Label 'Windows x64 setup installer'
$Context.CurrentState.Version = $X64Asset.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = "https://rustedit.dev/downloads/$($X64Asset.file)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = "https://rustedit.dev/downloads/$($X64Asset.file)"
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.apps -Predicate { $_.app -eq 'gui' -and $_.os -eq 'windows' -and $_.arch -eq 'arm64' -and $_.kind -eq 'exe' } -NameProperty 'file' -Label 'Windows arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'user'
  InstallerUrl = "https://rustedit.dev/downloads/$($Arm64Asset.file)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'machine'
  InstallerUrl = "https://rustedit.dev/downloads/$($Arm64Asset.file)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetimeoffset]::Parse($Release.builtAt, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime

    $ReleaseNotesUrl = "https://rustedit.dev/downloads/$($Release.notes)"

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    $ReleaseNotesDocument = Invoke-WebRequest -Uri $ReleaseNotesUrl | Read-ResponseContent | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    # The notes document is cumulative: this build's sections come first, then the previous builds
    # and the download instructions, which are not release notes for this version.
    $Skip = $false
    $SkippedHeadingLevel = 0
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*(Last week|Earlier|Downloads)'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
      }
      if (-not $Skip) { $Node }
    }

    # ReleaseNotes (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
