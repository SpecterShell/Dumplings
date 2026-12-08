param($Context)

$Prefix = 'https://nuphos-releases.s3.amazonaws.com/desktop/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-ElectronBuilderUpdateFeed

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object1.Files.Where({ $_.Url.Contains('-x64') }, 'First')[0].Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object1.Files.Where({ $_.Url.Contains('-arm64') }, 'First')[0].Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/nuphos/nuphos/releases'
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/nuphos/nuphos/releases/tags/v$($TaskUpdate.CandidateState.Version)"

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    # ReleaseNotes (en-US)
    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      # The body ends with installer links and the auto-generated contributor list, which add nothing to the manifest.
      $ReleaseNotesBody = $Object2.body -replace '(?ms)^##\s+Download\b.*?(?=^##\s|\z)', ''
      $ReleaseNotesBody = $ReleaseNotesBody -replace '(?ms)^##\s+New Contributors\b.*\z', ''
      # Drop the leading signed/installer build list
      $ReleaseNotesBody = $ReleaseNotesBody -replace '(?m)^macOS builds are signed and notarized\.[^\r\n]*\r?\n?', ''
      $ReleaseNotesBody = ($ReleaseNotesBody -split "\r?\n" | Where-Object { $_ -notmatch '^\s*-\s*(macOS Apple Silicon|macOS Intel|Windows x64|Windows arm64|Linux x64|Linux arm64)\s*$' }) -join "`n"
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
