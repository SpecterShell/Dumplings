# DropDrawer ships one Windows artifact: an x64 Inno Setup installer built by the Windows installer workflow
# from deploy/windows/DropDrawer.iss. PrivilegesRequired is lowest and DefaultDirName is {localappdata}, so
# the installer is user scope only and has no dual-route or nested installer. The in-app updater reads public
# GitHub Releases for the repository (docs/APP_UPDATES.md), so the latest release tag is the vendor version
# source; prerelease tags such as vX.Y.Z-preview.N are excluded by releases/latest. The asset name is fixed,
# so the version-qualified download URL is used as InstallerUrl. Each release publishes SHA256SUMS.txt beside
# the assets, and that publisher-authored checksum is the authority for the installer hash. The notes are
# Chinese, matching the product page html lang="zh-CN" and the app's template-arb-file app_zh.arb.
$Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/StackTao/DropDrawer/releases/latest'

# Version
$this.CurrentState.Version = $Version = [string]$Release.tag_name -replace '^v'

# The Windows x64 setup is the only desktop Windows asset; the APK, IPA, dmg, AppImage, tar.gz and
# SHA256SUMS.txt entries in the same release are not.
$Asset = $Release.assets.Where({ $_.name -ceq 'DropDrawer-Windows-x64-Setup.exe' }, 'First')[0]
if (-not $Asset) {
  throw "The latest release does not provide DropDrawer-Windows-x64-Setup.exe."
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

# Publisher checksum
$ChecksumAsset = $Release.assets.Where({ $_.name -ceq 'SHA256SUMS.txt' }, 'First')[0]
if (-not $ChecksumAsset) {
  throw 'The latest release does not provide SHA256SUMS.txt to verify the installer against.'
}
$ExpectedSha256 = $null
foreach ($Line in ([string](Get-Content -LiteralPath (Get-TempFile -Uri ([string]$ChecksumAsset.browser_download_url) | ConvertTo-UnescapedUri) -Raw) | Split-LineEndings)) {
  $Match = [regex]::Match($Line.Trim(), '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)$')
  if ($Match.Success -and $Match.Groups['name'].Value -ceq 'DropDrawer-Windows-x64-Setup.exe') {
    $ExpectedSha256 = $Match.Groups['hash'].Value.ToLowerInvariant()
  }
}
if (-not $ExpectedSha256) {
  throw "SHA256SUMS.txt for version $Version has no entry for DropDrawer-Windows-x64-Setup.exe."
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Verify the download against the publisher's own checksum before manifest generation reuses the cached
    # file for hashing and installer analysis. Kept outside the recoverable blocks: an unverified artifact
    # must stop the run rather than degrade to a warning.
    $InstallerUrl = [string]$this.CurrentState.Installer[0].InstallerUrl
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ActualSha256 = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualSha256 -ne $ExpectedSha256) {
      throw "DropDrawer-Windows-x64-Setup.exe is $ActualSha256 but SHA256SUMS.txt for version $Version publishes $ExpectedSha256."
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Release.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Release.html_url
      }

      # The release body covers every platform. Drop the mobile-only section and let the persistent flag
      # swallow its trailing download and checksum paragraph; keep the remaining desktop entries verbatim.
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = foreach ($Node in @($ReleaseNotesDocument.ChildNodes)) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match 'iOS|Android|iPhone|下载|校验|SHA'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }

      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        throw "The release body for version $Version has no desktop change entries left after filtering."
      }

      # ReleaseNotes (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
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
