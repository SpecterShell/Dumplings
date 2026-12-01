$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/iebb/mithka/releases?per_page=100'
$WindowsReleases = foreach ($Release in $Object1) {
  $X64Asset = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'windows' -and $_.name -match 'setup' }, 'First')
  $Arm64Asset = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'windows' -and $_.name -match 'setup' }, 'First')
  if (-not $Release.draft -and -not $Release.prerelease -and $X64Asset -and $Arm64Asset) {
    [pscustomobject]@{
      Release    = $Release
      X64Asset   = $X64Asset[0]
      Arm64Asset = $Arm64Asset[0]
      Version    = $Release.tag_name -replace '^v'
    }
  }
}

$Object2 = $WindowsReleases | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$this.CurrentState.Version = $Object2.Version

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object2.X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Object2.Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object2.Release.published_at.ToUniversalTime()

      if (-not [string]::IsNullOrWhiteSpace($Object2.Release.body)) {
        $ReleaseNotesObject = $Object2.Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $ReleaseNotesNodes = @($ReleaseNotesObject.ChildNodes | Where-Object { $_.Name -ne '#text' -and $_.InnerText -notmatch '^\s*Source:' })
        $EnglishReleaseNotesNodes = $ReleaseNotesNodes | Where-Object { $_.InnerText -notmatch '[\u4e00-\u9fff]' }
        $ChineseReleaseNotesNodes = $ReleaseNotesNodes | Where-Object { $_.InnerText -match '[\u4e00-\u9fff]' }

        if ($EnglishReleaseNotesNodes) {
          # ReleaseNotes (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnglishReleaseNotesNodes | Get-TextContent | Format-Text
          }
        } else {
          $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
        }

        if ($ChineseReleaseNotesNodes) {
          # ReleaseNotes (zh-CN)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ChineseReleaseNotesNodes | Get-TextContent | Format-Text
          }
        } else {
          $this.Log("No ReleaseNotes (zh-CN) for version $($this.CurrentState.Version)", 'Warning')
        }
      } else {
        $this.Log("No ReleaseNotes for version $($this.CurrentState.Version)", 'Warning')
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2.Release.html_url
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
