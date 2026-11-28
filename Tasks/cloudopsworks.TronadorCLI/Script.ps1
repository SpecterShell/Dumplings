$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/cloudopsworks/tronador-cli/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# GoReleaser publishes one archive per GOOS and GOARCH pair together with the per-platform and
# aggregate checksum files, so the platform segment and the archive extension are tested as separate
# predicates. Each archive contains the release binary as tronador.exe.
$Asset = $Object1.assets.Where({ $_.name.Contains('_windows_amd64') -and $_.name.EndsWith('.zip') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'zip'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Asset = $Object1.assets.Where({ $_.name.Contains('_windows_arm64') -and $_.name.EndsWith('.zip') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'zip'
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

    try {
      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      } else {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object1.html_url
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
