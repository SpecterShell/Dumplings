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
        if ($ReleaseNotesObject.SelectSingleNode('./hr')) {
          foreach ($Locale in 'zh-CN', 'en-US') {
            # ReleaseNotes ($Locale)
            $this.CurrentState.Locale += [ordered]@{
              Locale = $Locale
              Key    = 'ReleaseNotes'
              Value  = $ReleaseNotesObject.SelectNodes($Locale -eq 'zh-CN' ? './node()[following-sibling::hr]' : './node()[preceding-sibling::hr]') | Get-TextContent | Format-Text
            }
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
