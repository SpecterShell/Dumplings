$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Aenvo/MuseLink/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' -and $_.name -notmatch 'portable|update' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        # The body repeats every section per language: "## Windows x64" holds the download table and
        # the Chinese changes, and "## English" holds the download text and the English changes.
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $TitlePatterns = [ordered]@{
          'zh-CN' = '本版本更新'
          'en-US' = "What'?s new"
        }
        foreach ($Locale in $TitlePatterns.Keys) {
          $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectNodes('./h2|./h3').Where({ $_.InnerText -match $TitlePatterns[$Locale] }, 'First')
          if (-not $ReleaseNotesTitleNode) {
            $this.Log("No ReleaseNotes ($Locale) for version $($this.CurrentState.Version)", 'Warning')
            continue
          }

          $Skip = $false
          $SkippedHeadingLevel = 0
          $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notmatch '^h[12]$'; $Node = $Node.NextSibling) {
            if ($Node.Name -match '^h([1-6])$') {
              $HeadingLevel = [int]$Matches[1]
              if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
                $Skip = $Node.InnerText -match '(?i)^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256|下载|校验和)\s*$'
                if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
              }
            }
            # A table in this body is a download and checksum listing, never a change entry.
            if (-not $Skip -and $Node.Name -ne 'table') { $Node }
          }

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

      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object1.html_url
      }
      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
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
