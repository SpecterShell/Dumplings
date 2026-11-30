$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/finogeeks/finsafe/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

# The Windows setup executable is named after the bare version, so the tag selects the asset directly.
# Each release also carries the macOS and Linux tar.zst CLI archives, the install-finshield.cmd
# assistant, and the SHA256SUMS list; none of those is a desktop installer.
$Asset = $Object1.assets.Where({ $_.name -eq "finshield-$Version-x64-setup.exe" }, 'First')[0]
if (-not $Asset) {
  throw "The latest release does not provide finshield-$Version-x64-setup.exe."
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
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

    # The release publishes SHA256SUMS for every asset, so verify the installer against it. The asset
    # lines are "<64 hex><spaces><name>", with the name free of spaces.
    $InstallerUrl = [string]$this.CurrentState.Installer[0].InstallerUrl
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'SHA256SUMS' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS to verify the installer against.'
    }
    $ExpectedHash = $null
    foreach ($Line in ([string](Get-Content -LiteralPath (Get-TempFile -Uri $ChecksumAsset.browser_download_url) -Raw) | Split-LineEndings)) {
      $Entries = $Line -split '\s+'
      if ($Entries[0] -match '^[0-9a-fA-F]{64}$' -and $Entries[-1].TrimStart('*') -eq $Asset.name) {
        $ExpectedHash = $Entries[0]
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "SHA256SUMS does not list $($Asset.name)."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $($Asset.name) does not match the SHA-256 published in SHA256SUMS."
    }

    try {
      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Object1.html_url
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

      # The body is bilingual and each language section repeats the same layout: an installation
      # walkthrough, an asset download table, and a checksum table ahead of the actual change list.
      # Walk each `## <language>` section separately, with its own Skip state, so the persistent flag
      # clears a subsection and its deeper headings until the next heading of the same or higher level.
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
          # Each language section opens with a bare in-page link to the other language.
          if ($Nodes.Count -eq 0 -and $Node.Name -eq 'p' -and $Node.SelectSingleNode('./a[starts-with(@href, "#")]')) { continue }
          $Nodes.Add($Node)
        }

        $Notes = $Nodes | Get-TextContent | Format-Text
        if ($Notes) {
          # ReleaseNotes ($($Section.Locale))
          $this.CurrentState.Locale += [ordered]@{
            Locale = $Section.Locale
            Key    = 'ReleaseNotes'
            Value  = $Notes
          }
        } else {
          $this.Log("No ReleaseNotes ($($Section.Locale)) for version $Version", 'Warning')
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
