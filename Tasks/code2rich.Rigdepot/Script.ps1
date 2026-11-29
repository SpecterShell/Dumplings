$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/code2rich/rigdepot/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Only the two Windows archives install rgd on Windows. The darwin and linux tar.gz assets are other
# platforms, the *.sbom.json and install.* assets are not installers, and every rgd-server artifact is
# the server, which does not support Windows. Each archive holds rgd.exe at its root beside notices and
# completion scripts, so the authored NestedInstallerFiles paths do not change with the version and are
# left out of the state.
$AssetX64 = $Object1.assets.Where({ $_.name -eq "rgd_${Version}_windows_amd64.zip" }, 'First')[0]
$AssetArm64 = $Object1.assets.Where({ $_.name -eq "rgd_${Version}_windows_arm64.zip" }, 'First')[0]
if (-not $AssetX64 -or -not $AssetArm64) {
  throw "The latest release does not provide both rgd_${Version}_windows_amd64.zip and rgd_${Version}_windows_arm64.zip."
}

$Assets = [ordered]@{
  x64   = $AssetX64
  arm64 = $AssetArm64
}

foreach ($Architecture in $Assets.Keys) {
  $this.CurrentState.Installer += [ordered]@{
    Architecture        = $Architecture
    InstallerType       = 'zip'
    NestedInstallerType = 'portable'
    InstallerUrl        = $Assets[$Architecture].browser_download_url | ConvertTo-UnescapedUri
  }
}

# Release sections mix product changes with distribution text. The "Getting it" bullet, in English or
# Chinese, only lists archives, install scripts, checksums and third-party notices, so its list item is
# dropped while the surrounding change bullets stay.
$DownloadBulletPattern = '^\s*(Getting it|怎么获取)'

$TrimDownloadBullet = {
  param($Nodes)
  $Kept = @()
  foreach ($Node in $Nodes) {
    if ($Node.Name -in 'ul', 'ol') {
      $Items = @($Node.ChildNodes | Where-Object { $_.Name -eq 'li' })
      if (-not $Items) { continue }
      foreach ($Item in @($Items | Where-Object { $_.InnerText -match $DownloadBulletPattern })) {
        [void]$Node.RemoveChild($Item)
      }
      if (-not @(($Node.ChildNodes | Where-Object { $_.Name -eq 'li' }))) { continue }
    }
    $Kept += $Node
  }
  return $Kept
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

    # checksums.txt lists every release asset, so each installer hash is taken from it and the
    # downloaded archive is confirmed against the recorded value. The verified files are registered as
    # the task's installer cache, which is what manifest generation hashes instead of re-downloading.
    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'checksums.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide checksums.txt.'
    }
    $ChecksumLines = [string](Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw) | Split-LineEndings
    foreach ($Architecture in $Assets.Keys) {
      $Asset = $Assets[$Architecture]
      $ExpectedHash = $null
      foreach ($Line in $ChecksumLines) {
        $Entries = $Line -split '\s+'
        if ($Entries[0] -match '^[0-9a-fA-F]{64}$' -and $Entries[1].TrimStart('*') -eq $Asset.name) {
          $ExpectedHash = $Entries[0]
          break
        }
      }
      if (-not $ExpectedHash) {
        throw "checksums.txt does not list $($Asset.name)."
      }

      $InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
      $InstallerFile = Get-TempFile -Uri $InstallerUrl
      if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
        throw "The downloaded $($Asset.name) does not match the SHA-256 published in checksums.txt."
      }
      $this.InstallerFiles[$InstallerUrl] = $InstallerFile
    }

    try {
      # ReleaseNotes (en-US) and ReleaseNotesUrl (en-US)
      # The release body is the version's CHANGELOG.md section, published by the project's own release
      # tool, so it is used verbatim apart from the download bullet above.
      $ReleaseNotesDocument = [string]$Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotes = [string]((& $TrimDownloadBullet -Nodes $ReleaseNotesDocument.ChildNodes) | Get-TextContent | Format-Text)
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        $this.Log("ReleaseNotes (en-US) for version $Version is empty.", 'Warning')
      } else {
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }

        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = [string]$Object1.html_url
        }
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN)
      # The GitHub release body is English only. CHANGELOG.zh-CN.md is its maintained Chinese
      # counterpart, so the localized notes and their URL come from that file. Sections are newest
      # first and headed `## <version>（<date>）`.
      $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/code2rich/rigdepot/HEAD/CHANGELOG.zh-CN.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $VersionPattern = "^\[?$([regex]::Escape($Version))\]?(?![0-9])"
      $ReleaseNotesTitleNode = $null
      foreach ($Node in $Changelog.ChildNodes) {
        if ($Node.Name -match '^h[12]$' -and $Node.InnerText -match $VersionPattern) {
          $ReleaseNotesTitleNode = $Node
          break
        }
      }
      if (-not $ReleaseNotesTitleNode) {
        throw "CHANGELOG.zh-CN.md has no section for version $Version."
      }

      $SectionNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notmatch '^h[12]$'; $Node = $Node.NextSibling) { $Node }
      $ReleaseNotesZh = [string]((& $TrimDownloadBullet -Nodes $SectionNodes) | Get-TextContent | Format-Text)
      if ([string]::IsNullOrWhiteSpace($ReleaseNotesZh)) {
        throw "The CHANGELOG.zh-CN.md section for version $Version is empty."
      }

      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesZh
      }

      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://github.com/code2rich/rigdepot/blob/HEAD/CHANGELOG.zh-CN.md'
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
