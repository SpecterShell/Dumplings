$Prefix = 'https://storage.googleapis.com/mistralai-ci-desktop-app/'

# electron-updater feed for the Windows desktop build. Invoke-RestMethod returns the YAML text
# because the bucket serves it as a generic object, so keep it for the releaseNotes field that the
# update-feed converter does not expose.
$LatestYaml = [string](Invoke-RestMethod -Uri "${Prefix}latest.yml")
$Object1 = $LatestYaml | ConvertFrom-ElectronBuilderUpdateFeed

# Version
$this.CurrentState.Version = $Object1.Version

$Asset = @($Object1.Files).Where({ [string]$_.Url -match '(?i)\.exe$' -and [string]$_.Url -notmatch '(?i)blockmap|update' }, 'First')[0]
if (-not $Asset) {
  throw "latest.yml does not publish a Windows setup executable for version $($Object1.Version)."
}
if ($Asset.Url -ne $Object1.Path) {
  throw "latest.yml files[0] ($($Asset.Url)) does not match the feed path ($($Object1.Path))."
}

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Asset.Url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.ReleaseDate | Get-Date -AsUTC
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    $InstallerUrl = [string]$this.CurrentState.Installer[0].InstallerUrl
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    # The feed publishes a Base64 SHA-512 only, so use it to confirm the downloaded asset is the one
    # the feed describes. Manifest generation computes the SHA-256 that WinGet requires.
    $ExpectedHash = [BitConverter]::ToString([Convert]::FromBase64String([string]$Asset.Sha512)) -replace '-'
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA512).Hash -ine $ExpectedHash) {
      throw 'The downloaded installer does not match the SHA-512 published in latest.yml.'
    }
    if ([long]$Asset.Size -ne (Get-Item -LiteralPath $InstallerFile).Length) {
      throw "latest.yml declares $([long]$Asset.Size) bytes, but the downloaded installer is $((Get-Item -LiteralPath $InstallerFile).Length) bytes."
    }

    try {
      $ReleaseNotesMarkdown = [string]($LatestYaml | ConvertFrom-Yaml).releaseNotes
      if ([string]::IsNullOrWhiteSpace($ReleaseNotesMarkdown)) {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        $ReleaseNotesObject = $ReleaseNotesMarkdown | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis'

        # The notes open with a single "## What's New in <version>" heading. It labels the release
        # instead of describing a change, so keep only the entries that follow it.
        $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode('./h2')
        if ($ReleaseNotesTitleNode) {
          $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) { $Node }
        } else {
          $ReleaseNotesNodes = $ReleaseNotesObject.ChildNodes
        }

        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
        } else {
          # ReleaseNotes (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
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
