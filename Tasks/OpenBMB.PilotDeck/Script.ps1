$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/OpenBMB/PilotDeck/releases/latest'

# The daily release is tagged with a date (v2026.11.26) while apps/desktop/scripts/release-version.mjs
# builds the packaged version as year.(month*100+day).revision, so this release is 2026.1126.0 and a
# same-day rerun appends an -rN suffix to the tag instead of repeating it. Take the version from the
# setup asset name, which is electron-builder's ${version} and equals the installer FileVersion.
$Object2 = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('win-x64') -and $_.name -match 'setup' }, 'First')[0]

# Version
$this.CurrentState.Version = $Object2.name -replace '^PilotDeck-|-win-[a-z0-9]+-setup\.exe$'

# Installer
# The same release carries the mac dmg and zip, the linux deb and rpm, the electron-updater latest-*.yml
# feeds, release.json, SHA256SUMS.txt and the per-asset .blockmap indexes, so the exe extension, the
# win-x64/win-arm64 token and the setup token together select each NSIS setup. The build sets
# nsis.perMachine, so both setups install for every user under %ProgramFiles%\PilotDeck.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2.browser_download_url | ConvertTo-UnescapedUri
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('win-arm64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # create-release-notes.mjs writes a Downloads table of per-platform installer links ahead of the
      # GitHub-generated change list, so skip that heading and keep the remaining sections. The notes are
      # English while the default locale is zh-CN, so they target the en-US document only.
      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256|下载|校验和)\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip) { $Node }
        }

        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        $this.Log("No ReleaseNotes for version $($this.CurrentState.Version)", 'Warning')
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object1.html_url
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
