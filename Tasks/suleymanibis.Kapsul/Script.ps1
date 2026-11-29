$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/suleymanibis/kapsul-desk/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# electron-builder NSIS media only. Kapsul-<version>-Portable.exe is a portable
# target and must not replace the installable setup. SHA256SUMS.txt is not an installer.
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Kapsul' -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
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
      # The default locale of this package is tr-TR, so the bilingual
      # Turkish-first release body is authored without a zh-CN override.
      $this.CurrentState.Locale += [ordered]@{ Locale = 'tr-TR'; Key = 'ReleaseNotesUrl'; Value = $null }
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(İndirme|İndir|Downloads?|Hash(es)?|Checksums?|SHA-?256|下载|校验和)\b'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      $Notes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($Notes) {
        # ReleaseNotes (tr-TR)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'tr-TR'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }

        # ReleaseNotesUrl (tr-TR)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'tr-TR'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
        }
      } else {
        $this.Log("No ReleaseNotes (tr-TR) for version $($this.CurrentState.Version)", 'Warning')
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
