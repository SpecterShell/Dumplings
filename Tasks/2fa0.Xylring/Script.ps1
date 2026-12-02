$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/2fa0/xylring/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# The same release carries the portable .zip and .tar.gz payloads, the per-version .delta update
# payloads and the update-feed .json files, so the exe, amd64 and setup tokens together select only the
# NSIS setup, which installs to %LocalAppData%\Programs\Xylring for the current user.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('amd64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # The release body is bilingual: the "更新内容" section feeds zh-CN and the "Changes" section feeds
      # en-US. Each section runs to the next heading, and the body carries no download or checksum
      # section, so no nodes need skipping beyond the heading boundary.
      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        foreach ($Locale in 'en-US', 'zh-CN') {
          $Title = $Locale -eq 'zh-CN' ? '更新内容' : 'Changes'
          $TitleNode = $ReleaseNotesObject.SelectSingleNode("//h3[text()='$Title']")
          $ReleaseNotesNodes = for ($Node = $TitleNode.NextSibling; $Node -and $Node.Name -notmatch '^h[1-3]$'; $Node = $Node.NextSibling) { $Node }

          # ReleaseNotes ($Locale)
          $this.CurrentState.Locale += [ordered]@{
            Locale = $Locale
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
          }
        }
      } else {
        $this.Log("No ReleaseNotes for version $($this.CurrentState.Version)", 'Warning')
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
