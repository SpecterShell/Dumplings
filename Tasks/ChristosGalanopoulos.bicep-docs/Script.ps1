$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/christosgalano/bicep-docs/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# GoReleaser names each archive after its target platform rather than the version, so the platform
# segment and the archive extension are tested as separate predicates. This rejects the co-shipped
# `.sbom.json` and aggregate checksum files, and each archive holds a single user-facing binary
# named bicep-docs.exe. Windows ships amd64 and arm64 builds.
$Asset = $Object1.assets.Where({ $_.name.Contains('_windows_amd64') -and $_.name.EndsWith('.zip') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  InstallationMetadata = [ordered]@{ DefaultInstallLocation = '%LocalAppData%\Microsoft\WinGet\Packages\ChristosGalanopoulos.bicep-docs_Microsoft.Winget.Source_8wekyb3d8bbwe' }
}

$Asset = $Object1.assets.Where({ $_.name.Contains('_windows_arm64') -and $_.name.EndsWith('.zip') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  InstallationMetadata = [ordered]@{ DefaultInstallLocation = '%LocalAppData%\Microsoft\WinGet\Packages\ChristosGalanopoulos.bicep-docs_Microsoft.Winget.Source_8wekyb3d8bbwe' }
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
