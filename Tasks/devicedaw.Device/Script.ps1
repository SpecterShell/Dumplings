# Device is a cross-platform DAW released from the devicedaw GitHub organization. Each release carries
# a versioned Inno Setup installer (Device-<version>-windows-x64-setup.exe), an unversioned rolling copy of
# the same bytes, and a release-wide SHA256SUMS.txt. The tag is the version, so the versioned asset name is
# used for the manifest and the published checksum is the authority for the installer hash.
$Object = Invoke-GitHubApi -Uri 'https://api.github.com/repos/devicedaw/device/releases/latest'

# Version
$this.CurrentState.Version = [string]$Object.tag_name -replace '^v'
$Version = $this.CurrentState.Version

# Installer
$InstallerName = "Device-${Version}-windows-x64-setup.exe"
$InstallerAsset = $Object.assets.Where({ $_.name -ceq $InstallerName }, 'First')[0]
if (-not $InstallerAsset) {
  throw "Release $($Object.tag_name) does not publish $InstallerName."
}
$InstallerUrl = $InstallerAsset.browser_download_url | ConvertTo-UnescapedUri

# One x64 asset backs both authored scopes, so Scope stays a wildcard selector and the updater preserves
# the user and machine entries along with their /CURRENTUSER and /ALLUSERS switches.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $InstallerUrl
}

# Publisher checksums
$ChecksumAsset = $Object.assets.Where({ $_.name -ceq 'SHA256SUMS.txt' }, 'First')[0]
if (-not $ChecksumAsset) {
  throw "Release $($Object.tag_name) has no SHA256SUMS.txt."
}
$Checksums = Invoke-RestMethod -Uri ($ChecksumAsset.browser_download_url | ConvertTo-UnescapedUri)
$ExpectedHashes = [ordered]@{}
foreach ($Line in ($Checksums -split "`r?`n")) {
  $Match = [regex]::Match($Line.Trim(), '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)$')
  if ($Match.Success) {
    $ExpectedHashes[$Match.Groups['name'].Value] = $Match.Groups['hash'].Value.ToLowerInvariant()
  }
}
if (-not $ExpectedHashes.Contains($InstallerName)) {
  throw "SHA256SUMS.txt has no entry for $InstallerName."
}
$ExpectedSha256 = $ExpectedHashes[$InstallerName]

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Verify the download against the publisher's own checksums before manifest generation reuses the
    # cached file for hashing and installer analysis.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ActualSha256 = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualSha256 -ne $ExpectedSha256) {
      throw "$InstallerName is $ActualSha256 but SHA256SUMS.txt publishes $ExpectedSha256."
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (en-GB)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object.html_url
      }

      if ([string]::IsNullOrWhiteSpace($Object.body)) {
        $this.Log("No ReleaseNotes (en-GB) for version $Version", 'Warning')
      } else {
        # The release body is CHANGELOG.md plus GitHub's generated pull-request list. Keep the change
        # sections and drop the generated tail, which is only links.
        $ReleaseNotesObject = $Object.body | Convert-MarkdownToHtml -Extensions 'advanced', 'gfm-pipetables', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = foreach ($Node in $ReleaseNotesObject.SelectNodes('./*')) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match "What's Changed|Full Changelog|Download|Checksum|SHA-?256|Assets"
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip) { $Node }
        }
        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          throw "Release $($Object.tag_name) has no change entries left after filtering the generated tail."
        }

        # ReleaseNotes (en-GB)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-GB'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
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
