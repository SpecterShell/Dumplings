$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/ja7er/factuio/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

$Version = [string]$this.CurrentState.Version

# The release publishes one Windows archive, named factuio-<tag>-<Rust target triple>.zip. Matching the
# assembled name exactly keeps the macOS and Linux tarballs and the aggregate SHA256SUMS.txt out of the
# selection. The archive wraps a single top-level folder named after the asset without its extension.
$AssetName = "factuio-v$Version-x86_64-pc-windows-msvc.zip"
$Asset = $Object1.assets.Where({ $_.name -eq $AssetName }, 'First')[0]
if (-not $Asset) {
  throw "The latest release does not provide $AssetName."
}
$RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)/factuio.exe"

$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = $RelativeFilePath
      PortableCommandAlias = 'factuio'
    }
  )
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Required installer evidence stays outside any recoverable try/catch.
    $InstallerUrl = [string]$Asset.browser_download_url | ConvertTo-UnescapedUri
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'SHA256SUMS.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS.txt to verify the installer against.'
    }
    # Format: "<64 hex><two spaces><asset name>", one line per published archive.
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
      throw "SHA256SUMS.txt does not list $($Asset.name)."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $($Asset.name) does not match the SHA-256 published in SHA256SUMS.txt."
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # The default locale of this package is en-GB, so zh-CN inherits ReleaseNotes and ReleaseNotesUrl.
      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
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
          # GitHub appends a bare "Full Changelog" compare link after the change list.
          if ($Node.InnerText -match '(?i)^\s*Full Changelog\b') { continue }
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
