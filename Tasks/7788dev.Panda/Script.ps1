$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/7788dev/PandaTv/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.StartsWith('Panda-') -and $_.name.EndsWith('-Setup.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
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
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '下载|附件|校验|验证|签名|赞助|Download|Assets|Checksum|Validation|Sponsors' -or $Node.InnerText -match '^\s*(Panda TV|Android TV|TV\b|iPad|Android)'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Skip) { continue }
        $Text = $Node.InnerText
        if ($Text -match '^\s*Full Changelog\s*:' -or $Text -match 'SHA-?256SUMS') { continue }
        if ($Node.Name -eq 'table' -and $Text -match 'Setup\.exe|\.apk|\.ipa|SHA-?256') { continue }
        $Node
      }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (zh-CN)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }

        # ReleaseNotesUrl (zh-CN)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
        }
      } else {
        $this.Log("No ReleaseNotes (zh-CN) for version $($this.CurrentState.Version)", 'Warning')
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
