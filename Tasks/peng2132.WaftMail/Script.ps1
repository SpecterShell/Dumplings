$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/peng2132/WaftMail/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# Tauri bundles one Windows setup per architecture named ${version}_${arch}-setup.exe, so the exe
# extension, the x64 token and the setup token together select it and also drop the matching
# Waft_..._x64-setup.exe.sig. The release carries no win-x86 or win-arm64 setup, and the mac dmg and
# tar.gz, the linux deb and AppImage, latest.json, the updater signatures and SHA256SUMS.txt are all
# excluded by the same three predicates. The bundle sets no nsis.perMachine and the installer requests
# asInvoker, so the setup installs for the current user under %LocalAppData%\Waft.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # The workflow writes the same change list twice, as an h2 更新内容 section followed by an h2
      # What's new section, then the h2 下载 and Downloads asset paragraphs. Each heading only moves the
      # kept flag and is never emitted, so one loop takes the section for each manifest locale and the
      # download text is left out of both. The release page itself stays the single ReleaseNotesUrl.
      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

        $Keep = $false
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h[1-6]$') {
            $Keep = [bool]($Node.InnerText -match '^\s*What''s new\s*$')
          } elseif ($Keep) {
            $Node
          }
        }
        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }

        $Keep = $false
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h[1-6]$') {
            $Keep = [bool]($Node.InnerText -match '^\s*更新内容\s*$')
          } elseif ($Keep) {
            $Node
          }
        }
        # ReleaseNotes (zh-CN)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        $this.Log("No GitHub release body for version $($this.CurrentState.Version)", 'Warning')
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object1.html_url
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
