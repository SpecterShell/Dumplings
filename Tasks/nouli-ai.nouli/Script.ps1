$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/nouli-ai/nouli/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

$Version = [string]$this.CurrentState.Version

# Rust target triples published as nouli-<version>-<triple>.zip, plus the manifest architecture.
# Matching the assembled name exactly keeps the aarch64-apple-darwin tarball and every .sha256
# sidecar out of the selection.
$Architectures = [ordered]@{
  x64   = 'x86_64-pc-windows-msvc'
  arm64 = 'aarch64-pc-windows-msvc'
}
$SelectedAssets = [ordered]@{}
foreach ($Architecture in $Architectures.Keys) {
  $AssetName = "nouli-$Version-$($Architectures[$Architecture]).zip"
  $Asset = $Object1.assets.Where({ $_.name -eq $AssetName }, 'First')[0]
  if (-not $Asset) {
    throw "The latest release does not provide $AssetName."
  }
  $SelectedAssets[$Architecture] = $Asset
  $this.CurrentState.Installer += [ordered]@{
    Architecture         = $Architecture
    InstallerType        = 'zip'
    NestedInstallerType  = 'portable'
    InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
    NestedInstallerFiles = @(
      [ordered]@{
        RelativeFilePath     = 'nouli.exe'
        PortableCommandAlias = 'nouli'
      }
    )
  }
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Required installer evidence stays outside any recoverable try/catch.
    foreach ($Architecture in $SelectedAssets.Keys) {
      $Asset = $SelectedAssets[$Architecture]
      $InstallerUrl = [string]$Asset.browser_download_url | ConvertTo-UnescapedUri
      $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

      $ChecksumAsset = $Object1.assets.Where({ $_.name -eq "$($Asset.name).sha256" }, 'First')[0]
      if (-not $ChecksumAsset) {
        throw "The latest release does not provide $($Asset.name).sha256 to verify the installer against."
      }
      # Format: "<64 hex><two spaces><asset name>", LF endings, no binary marker.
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
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # The default locale of this package is en-US, so zh-CN inherits ReleaseNotesUrl only.
      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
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
          $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
        } else {
          # ReleaseNotes (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }

          # ReleaseNotesUrl (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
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
