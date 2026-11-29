$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/on-overdrive/overdrive/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Installer
# Release assets are versionless: the Windows media are fixed names under the tag URL
# (overdrive-windows-amd64-installer.exe, overdrive-windows-amd64.zip). Require the
# installer form plus the amd64 architecture token so the zip and any future arm64
# build cannot be selected by accident.
$Asset = $Object1.assets.Where({
  $_.name.EndsWith('.exe') -and
  $_.name -match 'overdrive' -and
  $_.name -match 'windows' -and
  $_.name -match 'amd64' -and
  $_.name -match 'installer' -and
  $_.name -notmatch 'portable|update|delta'
}, 'First')[0]
if (-not $Asset) {
  throw 'The latest release does not provide a Windows amd64 installer.'
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    # Required installer evidence stays outside any recoverable try/catch.
    $InstallerUrl = [string]$this.CurrentState.Installer[0].InstallerUrl
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ChecksumAsset = $Object1.assets.Where({ $_.name -match '^SHA256SUMS(\.txt)?$' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS to verify the installer against.'
    }
    # Format: "<64 hex><two spaces><asset name>" per line, LF endings, no binary marker.
    $ChecksumText = [string](Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw)
    $ExpectedHash = $null
    foreach ($Line in $ChecksumText | Split-LineEndings) {
      $Entries = $Line -split '\s+'
      if ($Entries[0] -match '^[0-9a-fA-F]{64}$' -and $Entries[1].TrimStart('*') -eq $Asset.name) {
        $ExpectedHash = $Entries[0]
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "$($ChecksumAsset.name) does not list $($Asset.name)."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $($Asset.name) does not match the SHA-256 published in $($ChecksumAsset.name)."
    }

    try {
      # The default locale of this package is en-GB, so only that locale is authored.
      $this.CurrentState.Locale += [ordered]@{ Locale = 'en-GB'; Key = 'ReleaseNotesUrl'; Value = $null }

      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        # The body follows Keep a Changelog and wraps at 80 columns, so a single newline is a soft
        # wrap rather than a hard line break: hardlinebreak must stay disabled here.
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis'
        $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
        $Skip = $false
        $SkippedHeadingLevel = 0
        foreach ($Node in $ReleaseNotesObject.ChildNodes) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '(?i)^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-?256|下载|校验和)\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip -or $Node.Name -eq 'h1') { continue }
          $ReleaseNotesNodes.Add($Node)
        }

        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
        } else {
          # ReleaseNotes (en-GB)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-GB'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }

          # ReleaseNotesUrl (en-GB)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-GB'
            Key    = 'ReleaseNotesUrl'
            Value  = [string]$Object1.html_url
          }
        }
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
