$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/nachr-x/nnstream/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# The release carries one Windows artifact, the Inno Setup host installer, plus the macOS client image
# named nnStream-<version>-arm64.dmg. The .dmg is the Apple Silicon client and is never a Windows
# installer, so select the host setup by its exact name and fail when it is absent.
$Asset = $Object1.assets.Where({ $_.name -eq "nnStream-Host-Setup-$Version-x64.exe" }, 'First')[0]
if (-not $Asset) {
  throw "The latest release does not provide nnStream-Host-Setup-$Version-x64.exe."
}

$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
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
      # ReleaseNotes (en-US)
      # The body is a "What's Changed" change list, so it is used as-is. Each bullet is one line in
      # the source, which requires the hardlinebreak extension to keep them separate.
      $ReleaseNotes = [string]($Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text)
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        $this.Log("ReleaseNotes (en-US) for version $Version is empty.", 'Warning')
      } else {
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
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN)
      # The GitHub release body is English only. The repository keeps a Chinese changelog whose
      # version sections mirror CHANGELOG.md, so the localized notes come from CHANGELOG_CN.md and its
      # rendered page is the localized notes URL. Sections are newest first and headed
      # `## [<version>] - <date>`.
      $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/nachr-x/nnstream/HEAD/CHANGELOG_CN.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $VersionPattern = "^\[?$([regex]::Escape($Version))\]?(\s|$)"
      $ReleaseNotesTitleNode = $null
      foreach ($Node in $Changelog.ChildNodes) {
        if ($Node.Name -match '^h[12]$' -and $Node.InnerText -match $VersionPattern) {
          $ReleaseNotesTitleNode = $Node
          break
        }
      }
      if (-not $ReleaseNotesTitleNode) {
        throw "CHANGELOG_CN.md has no section for version $Version."
      }

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notmatch '^h[12]$'; $Node = $Node.NextSibling) { $Node }
      $ReleaseNotesZh = [string]($ReleaseNotesNodes | Get-TextContent | Format-Text)
      if ([string]::IsNullOrWhiteSpace($ReleaseNotesZh)) {
        throw "The CHANGELOG_CN.md section for version $Version is empty."
      }

      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesZh
      }

      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://github.com/nachr-x/nnstream/blob/HEAD/CHANGELOG_CN.md'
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
