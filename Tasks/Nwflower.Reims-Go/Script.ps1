$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Nwflower/Reims-Go/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Installer
# The release publishes one Windows artifact, named with the tag rather than the bare version, plus
# SHA256SUMS.txt. The portable runtime ships as separate non-prerelease runtime-* releases, so the
# numeric-version and exact asset-name guards above are what keep a runtime release from being
# selected as the desktop artifact.
$AssetX64 = $Object1.assets.Where({ $_.name -eq "reims-go-v$($this.CurrentState.Version)-windows-amd64.exe" }, 'First')[0]
if (-not $AssetX64) {
  throw "The latest release does not provide reims-go-v$($this.CurrentState.Version)-windows-amd64.exe."
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $AssetX64.browser_download_url | ConvertTo-UnescapedUri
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

    $InstallerUrl = $AssetX64.browser_download_url | ConvertTo-UnescapedUri
    $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'SHA256SUMS.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS.txt.'
    }
    $ExpectedHash = $null
    foreach ($Line in ([string](Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw) | Split-LineEndings)) {
      $Entries = $Line -split '\s+'
      if ($Entries[0] -match '^[0-9a-fA-F]{64}$' -and $Entries[-1].TrimStart('*') -eq $AssetX64.name) {
        $ExpectedHash = $Entries[0]
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "SHA256SUMS.txt does not list $($AssetX64.name)."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $($AssetX64.name) does not match the SHA-256 published in SHA256SUMS.txt."
    }

    # The verified download is reused by manifest generation instead of being fetched again.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile

    try {
      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Object1.html_url
      }

      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (zh-CN) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        # The release notes are Simplified Chinese only, so the en-US document keeps no ReleaseNotes.
        # The 下载 and 许可证 sections list assets, checksums and license terms rather than changes.
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = foreach ($Node in $ReleaseNotesObject.ChildNodes) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '下载|许可证'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip) { $Node }
        }

        # ReleaseNotes (zh-CN)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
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
