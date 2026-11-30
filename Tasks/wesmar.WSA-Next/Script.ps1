# The repository ships exactly one non-prerelease release, permanently tagged `latest`, and replaces
# its assets in place. The URL carries no version, the ProductCode is a fresh GUID on every build, and
# the signed redirect exposes no usable ETag or Last-Modified, so the artifact is tracked by SHA256 and
# the package version is read from the MSI's own ProductVersion property.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = 'https://github.com/wesmar/wsa-next/releases/download/latest/WSA-Next.msi'
}

$Result = $this.CheckInstallerUpdates(@{
  Validator   = 'Hash'
  ReadVersion = { param($Path) Read-ProductVersionFromMsi -Path $Path }
})

if ($Result.NeedsMetadata) {
  try {
    $Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/wesmar/wsa-next/releases/tags/latest'
  } catch {
    $_ | Out-Host
    $this.Log($_, 'Warning')
  }

  if ($Release) {
    try {
      # ReleaseTime
      # The `latest` release object was created once and keeps being re-uploaded, so published_at
      # names an older build. The selected asset's own upload date is the publication date of the
      # bytes that will actually be installed.
      $Asset = $Release.assets.Where({ $_.name -eq 'WSA-Next.msi' }, 'First')[0]
      if ($Asset) {
        $this.CurrentState.ReleaseTime = ([datetime]$Asset.created_at).ToUniversalTime()
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Release.html_url
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotes
      # The body leads with one summary paragraph, then the version-specific change section, then
      # download instructions, the asset table and support prose. Keep the summary and the changes.
      $Kept = [Collections.Generic.List[string]]::new()
      $Skipping = $false
      foreach ($Line in (([string]$Release.body) -split "`r?`n")) {
        if ($Line -match '^##\s') {
          $Skipping = $Line -notmatch "(?i)^##\s+(what.?s\s+is\s+new|what\s+is\s+new|new\s+in|changes)"
          if (-not $Skipping) { continue }
        }
        if ($Skipping) { continue }
        if ($Line -match '(?i)^\s*\*\*(Watch|Video)\s*:\*\*') { continue }
        $Kept.Add($Line)
      }
      $ReleaseNotes = (($Kept -join "`n").Trim()) |
        Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' |
        Get-TextContent | Format-Text
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        throw 'The latest release body has no version-specific change text.'
      }
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }
  }
}

$this.CompleteInstallerUpdates($Result)
