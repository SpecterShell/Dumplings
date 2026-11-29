$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/awxiaoxian2020/stilus/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# The release workflow compiles the Windows media name from the Cargo version and tags the release
# `v$Version`, so the setup installer is addressed by version rather than by an asset predicate.
$AssetName = "stilus-$($this.CurrentState.Version)-windows-x86_64-setup.exe"
$InstallerUrl = "https://github.com/awxiaoxian2020/stilus/releases/download/$($Object1.tag_name)/$AssetName"

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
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

    # `sha256sum` output: `<hex><separator><asset name>`, line feeds only, no binary-mode marker.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'SHA256SUMS.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS.txt.'
    }
    $ExpectedHash = $null
    foreach ($Line in ([string](Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw) | Split-LineEndings)) {
      $Entries = $Line -split '\s+'
      if ($Entries[0] -match '^[0-9a-fA-F]{64}$' -and $Entries[1].TrimStart('*') -eq $AssetName) {
        $ExpectedHash = $Entries[0]
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "SHA256SUMS.txt does not list $AssetName."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $AssetName does not match the SHA-256 published in SHA256SUMS.txt."
    }

    # The release body carries only the SignPath notice and a compare link, and the repository has no
    # changelog file, so the release provides no ReleaseNotes or ReleaseNotesUrl.
    $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')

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
