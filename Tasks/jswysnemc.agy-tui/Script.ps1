$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/jswysnemc/agy-tui/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

$ZipAsset = $Object1.assets.Where({ $_.name -eq 'agy-tui-windows-x86_64.zip' }, 'First')[0]
$InstallerUrl = $ZipAsset.browser_download_url | ConvertTo-UnescapedUri

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'agy-tui.exe'; PortableCommandAlias = 'agy-tui' })
  Commands             = @('agy-tui')
  Dependencies         = @([ordered]@{ PackageIdentifier = 'Microsoft.VCRedist.2015+.x64' })
  InstallerUrl         = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The release publishes a per-asset .sha256 sidecar, so verify the archive before manifest
    # generation reuses this download for hashing and nested-portable analysis.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ShaAsset = $Object1.assets.Where({ $_.name -eq "$($ZipAsset.name).sha256" }, 'First')[0]
    if ($ShaAsset) {
      $Expected = ((Invoke-RestMethod -Uri $ShaAsset.browser_download_url) -split '\s', 2)[0].Trim()
      $Actual = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash
      if ($Actual -ine $Expected) {
        throw "agy-tui-windows-x86_64.zip is $Actual but $($ShaAsset.name) publishes $Expected."
      }
    } else {
      $this.Log('No .sha256 sidecar for agy-tui-windows-x86_64.zip; the hash is left to manifest generation.', 'Warning')
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # The release body carries only an auto-generated "Full Changelog" link and no change entries,
      # so ReleaseNotes is not authored. Use that linked commit history when present.
      $ReleaseNotesUrl = $Object1.html_url
      $ChangelogLink = [regex]::Match([string]$Object1.body, 'https://github\.com/jswysnemc/agy-tui/commits/\S+')
      if ($ChangelogLink.Success) {
        $ReleaseNotesUrl = $ChangelogLink.Value
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl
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
