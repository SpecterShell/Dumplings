$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Henglie/Evihcra/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

# Every Windows archive is named after the version and the architecture and holds a top-level folder
# with the GUI executable inside; the Linux CLI tarball and SHA256SUMS.txt are not packaged.
foreach ($Architecture in 'x64', 'x86', 'arm64') {
  $Asset = $Object1.assets.Where({ $_.name -eq "Evihcra-$Version-windows-$Architecture.zip" }, 'First')[0]
  $this.CurrentState.Installer += [ordered]@{
    Architecture         = $Architecture
    InstallerType        = 'zip'
    NestedInstallerType  = 'portable'
    NestedInstallerFiles = @(
      [ordered]@{ RelativeFilePath = "Evihcra-$Version-windows-$Architecture\Evihcra.exe" }
      [ordered]@{ RelativeFilePath = "Evihcra-$Version-windows-$Architecture\evihcra-cli.exe"; PortableCommandAlias = 'evihcra-cli' }
    )
    InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  }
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
      # The body is bilingual: the Chinese release notes first, an English translation under an
      # `English` heading at the end. The Chinese walk stops there and the English walk starts there.
      $EnglishHeading = $ReleaseNotesObject.SelectSingleNode("./h3[contains(., 'English')]")

      # The 下载哪个？ section is a table of the release assets, so it is skipped until the next
      # heading of the same or a higher level, in the same way as other download sections.
      $ZhNodes = @()
      $Skip = $false
      $SkippedHeadingLevel = 0
      for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and $Node -ne $EnglishHeading; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(下载|Download)'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and $Node.Name -ne '#text') { $ZhNodes += $Node }
      }

      # ReleaseNotes (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ZhNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object1.html_url
      }

      if ($EnglishHeading) {
        $EnNodes = @($EnglishHeading.SelectNodes('./following-sibling::node()')) | Where-Object { $_.Name -ne '#text' }

        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNodes | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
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
