$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/bingjuu/anonGameTools/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesObject = $Object1.body.TrimStart([char]0xFEFF) | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $ChineseTitleNode = $ReleaseNotesObject.SelectSingleNode("./h3[contains(text(), '中文更新说明')]")
        $EnglishTitleNode = $ReleaseNotesObject.SelectSingleNode("./h3[contains(text(), 'English Release Notes')]")
        if ($ChineseTitleNode -and $EnglishTitleNode) {
          $ChineseNodes = for ($Node = $ChineseTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
          # ReleaseNotes (zh-CN)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ChineseNodes | Get-TextContent | Format-Text
          }
          $EnglishNodes = for ($Node = $EnglishTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
          # ReleaseNotes (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnglishNodes | Get-TextContent | Format-Text
          }
        } else {
          $this.Log("No bilingual release notes separator for version $($this.CurrentState.Version)", 'Warning')
        }
      } else {
        $this.Log("No GitHub release body for version $($this.CurrentState.Version)", 'Warning')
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
