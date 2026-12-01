$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/finogeeks/finsafe/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

# Installer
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

      if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
        $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

        $Sections = @(
          [ordered]@{
            Locale   = 'zh-CN'
            Heading  = '简体中文'
            SkipHead = '^\s*(Windows 安装|其他下载|文件校验|下载|校验)'
          }
          [ordered]@{
            Locale   = 'en-US'
            Heading  = 'English'
            SkipHead = '^\s*(Windows installation|Other downloads|Verification|Downloads?|Checksums?|Hash(es)?)'
          }
        )

        foreach ($Section in $Sections) {
          $SectionHeading = $ReleaseNotesDocument.SelectSingleNode("//h2[contains(., '$($Section.Heading)')]")
          if (-not $SectionHeading) {
            $this.Log("No $($Section.Locale) section in the release body for version $Version", 'Warning')
            continue
          }

          $Nodes = [System.Collections.Generic.List[object]]::new()
          $Skip = $false
          $SkippedHeadingLevel = 0
          for ($Node = $SectionHeading.NextSibling; $Node -and $Node.Name -notin @('h2', 'hr'); $Node = $Node.NextSibling) {
            if ($Node.Name -match '^h([1-6])$') {
              $HeadingLevel = [int]$Matches[1]
              if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
                $Skip = $Node.InnerText -match $Section.SkipHead
                if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
              }
            }
            if ($Skip -or $Node.Name -in @('#text', '#comment')) { continue }
            if ($Nodes.Count -eq 0 -and $Node.Name -eq 'p' -and $Node.SelectSingleNode('./a[starts-with(@href, "#")]')) { continue }
            $Nodes.Add($Node)
          }

          # ReleaseNotes ($($Section.Locale)
          $this.CurrentState.Locale += [ordered]@{
            Locale = $Section.Locale
            Key    = 'ReleaseNotes'
            Value  = $Nodes | Get-TextContent | Format-Text
          }
        }
      } else {
        $this.Log("No ReleaseNotes for version $Version", 'Warning')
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
