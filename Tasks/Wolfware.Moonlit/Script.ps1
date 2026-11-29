$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/wolfware-labs/moonlit/releases/latest'

# Version. The tag is `moonlit-v<Version>`, so strip the product prefix and the leading `v`.
$this.CurrentState.Version = $Object1.tag_name -replace '^moonlit-v', ''
if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw "The latest release tag $($Object1.tag_name) does not provide a numeric version."
}

# dist names the Windows MSI after the target triple only, so the asset name is stable while the tag
# carries the version. The remaining media are archives for other platforms, checksums, or packaging.
$AssetName = 'moonlit-x86_64-pc-windows-msvc.msi'
$InstallerUrl = $Object1.assets.Where({ $_.name -eq $AssetName }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
if (-not $InstallerUrl) {
  throw "The latest release does not provide $AssetName."
}

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The release publishes `<hex> *<name>` per asset, from `sha256sum --binary`. The leading asterisk is
    # the binary-mode marker, so compare on the recorded filename.
    $ChecksumAssetName = "$AssetName.sha256"
    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq $ChecksumAssetName }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw "The latest release does not provide $ChecksumAssetName."
    }
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ChecksumText = Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw
    $ExpectedHash = $null
    foreach ($Line in ($ChecksumText | Split-LineEndings)) {
      $Fields = $Line -split '\s+'
      if ($Fields[0] -match '^[0-9a-fA-F]{64}$' -and $Fields[1].TrimStart('*') -eq $AssetName) {
        $ExpectedHash = $Fields[0]
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "$ChecksumAssetName does not list $AssetName."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $AssetName does not match the SHA-256 published in $ChecksumAssetName."
    }

    $this.CurrentState.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # cargo-dist appends an "Install moonlit <version>" section of curl, irm, brew, and npm commands
      # after the change list, so stop the node walk at that heading.
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h[1-6]$' -and $Node.InnerText -match '^\s*Install ') { break }
        $Node
      }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes) {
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
          Value  = $Object1.html_url
        }
      } else {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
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
