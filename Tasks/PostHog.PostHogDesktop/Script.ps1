# PostHog/posthog publishes the desktop app alongside hobby, agent, phrocs, hog and mobile release
# streams, and GitHub marks the rolling hobby-latest as the repository's latest release, so
# /releases/latest resolves to a non-desktop tag. Read the release list and take the newest desktop tag.
$Object1 = (Invoke-GitHubApi -Uri 'https://api.github.com/repos/PostHog/posthog/releases?per_page=100').Where({ $_.tag_name.StartsWith('desktop-v') -and -not $_.prerelease }, 'First')

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^desktop-v'

# Installer
# electron-builder builds this as an NSIS setup (win.target is nsis and nsis.oneClick is false), and the
# release also carries the .blockmap delta index plus the mac, deb, rpm and AppImage assets for other
# platforms, so the exe, architecture and platform tokens together select the single Windows setup.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'win' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # No ReleaseNotes or ReleaseNotesUrl: the desktop release body is generated from an empty
      # "What's Changed" heading, a compare link and a downloads table of per-platform hashes, and
      # posthog.com/changelog covers the platform rather than these tags.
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
