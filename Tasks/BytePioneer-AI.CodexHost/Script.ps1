$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/BytePioneer-AI/codex-host/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Separator = $ReleaseNotesObject.SelectSingleNode('./hr')
        if ($Separator) {
          foreach ($Locale in 'zh-CN', 'en-US') {
            $ReleaseNotesNodes = if ($Locale -eq 'zh-CN') {
              for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node -ne $Separator; $Node = $Node.NextSibling) { $Node }
            } else {
              for ($Node = $Separator.NextSibling; $Node -and -not ($Node.Name -match '^h[12]$' -and $Node.InnerText -match 'Install|致谢'); $Node = $Node.NextSibling) { $Node }
            }
            # ReleaseNotes ($Locale)
            $this.CurrentState.Locale += [ordered]@{
              Locale = $Locale
              Key    = 'ReleaseNotes'
              Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
            }
          }
        } else {
          # ReleaseNotes (zh-CN)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
          }
        }
      } else {
        $this.Log("No ReleaseNotes for version $($this.CurrentState.Version)", 'Warning')
      }

      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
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
