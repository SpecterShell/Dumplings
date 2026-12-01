$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/abedegno/borland-reborn/releases/latest'

# The repository tags each port release as bcc20-v<version>; other tags such as the asset-less
# bcc20-v1.0 announcement release are not this package's version line.
$this.CurrentState.Version = $Object1.tag_name -replace '^bcc20-v'

$ZipAsset = $Object1.assets.Where({ $_.name -eq 'bcc20-windows-x86_64.zip' }, 'First')[0]
if (-not $ZipAsset) {
  throw "Release $($Object1.tag_name) does not publish bcc20-windows-x86_64.zip; review the asset list before updating this task."
}
$InstallerUrl = $ZipAsset.browser_download_url | ConvertTo-UnescapedUri

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'bcc.exe'; PortableCommandAlias = 'bcc' })
  InstallerUrl         = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The release publishes no .sha256 sidecar, so verify the download against GitHub's own asset
    # digest before manifest generation reuses this file for hashing and nested-portable analysis.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    if ($ZipAsset.digest) {
      $Expected = $ZipAsset.digest -replace '^sha256:', ''
      $Actual = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash
      if ($Actual -ine $Expected) {
        throw "bcc20-windows-x86_64.zip is $Actual but the release asset digest is $Expected."
      }
    } else {
      $this.Log('The bcc20-windows-x86_64.zip asset publishes no digest; the hash is left to manifest generation.', 'Warning')
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # The body opens with a product summary and a Borland-headers notice, so only the section
      # below the "## Changes" heading is release notes.
      $Body = [string]$Object1.body
      $ChangesIndex = $Body.IndexOf('## Changes', [StringComparison]::Ordinal)
      if ($ChangesIndex -ge 0) {
        $ReleaseNotes = $Body.Substring($ChangesIndex) |
          Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' |
          Get-TextContent | Format-Text
        # An option that begins a list item keeps the bullet's space, leaving "- -B".
        $ReleaseNotes = (($ReleaseNotes -split "`r?`n") | ForEach-Object { $_ -replace '^- +', '- ' }) -join "`n"

        # ReleaseNotes (en-GB)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-GB'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      } else {
        $this.Log("No ReleaseNotes (en-GB) section for version $($this.CurrentState.Version)", 'Warning')
      }

      # ReleaseNotesUrl (en-GB)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Object1.html_url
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
