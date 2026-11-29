$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/TV-Rename/tvrename/releases/latest'

# releases/latest skips drafts and prereleases, so the 5.2.x "Beta" line is ignored.
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Installer
# Installer.nsi sets OutFile "TVRename-${TAG}-Installer.exe" and the release workflow passes
# /DTAG=<tag with its leading v>, so the asset name carries the tag rather than the bare version.
$Asset = $Object1.assets.Where({ $_.name -eq "TVRename-$($Object1.tag_name)-Installer.exe" }, 'First')[0]
if (-not $Asset) {
  throw "The latest release does not provide a TVRename-$($Object1.tag_name)-Installer.exe asset."
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  Scope         = 'machine'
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
      # The default locale of this package is en-GB, so zh-CN inherits ReleaseNotesUrl only.
      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
        foreach ($Node in $ReleaseNotesObject.ChildNodes) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '(?i)^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-?256|下载|校验和)\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Skip -or $Node.Name -eq 'h1') { continue }
          $ReleaseNotesNodes.Add($Node)
        }

        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
        } else {
          # ReleaseNotes (en-GB)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-GB'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }

          # ReleaseNotesUrl (en-GB)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-GB'
            Key    = 'ReleaseNotesUrl'
            Value  = [string]$Object1.html_url
          }
        }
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
