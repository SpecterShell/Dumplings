$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/efij/AgentDFIR/releases/latest'

# Version
$this.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

# The Windows assets are single-file Go console binaries, not setup programs, so each one is a
# portable installer whose only command is the documented `agentdfir` alias. The asset name carries
# the tag version and the Go architecture spelling, so the version selects it directly. Every
# release also publishes the macOS and Linux binaries with their tar.gz archives, the matching
# Windows .zip bundles, per-asset .sigstore.json proofs and one aggregate SHA256SUMS.txt.
$WindowsAssets = @(
  [ordered]@{Architecture = 'x64'; GoArchitecture = 'amd64' }
  [ordered]@{Architecture = 'arm64'; GoArchitecture = 'arm64' }
)
foreach ($WindowsAsset in $WindowsAssets) {
  $AssetName = "agentdfir-v$Version-windows-$($WindowsAsset.GoArchitecture).exe"
  $Asset = $Object1.assets.Where({ $_.name -eq $AssetName }, 'First')[0]
  if (-not $Asset) {
    throw "The latest release does not provide $AssetName."
  }
  $this.CurrentState.Installer += [ordered]@{
    Architecture  = $WindowsAsset.Architecture
    InstallerType = 'portable'
    InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
  }
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The release publishes SHA256SUMS.txt for every asset, so confirm each selected binary against
    # it and register the file. The checksum lines are "<64 hex><spaces><name>", with a leading `*`
    # on binary-mode names and no spaces in the names themselves.
    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'SHA256SUMS.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide SHA256SUMS.txt to verify the installers against.'
    }
    $PublishedHashes = @{}
    foreach ($Line in ([string](Get-Content -LiteralPath (Get-TempFile -Uri ($ChecksumAsset.browser_download_url | ConvertTo-UnescapedUri)) -Raw) | Split-LineEndings)) {
      $Entries = $Line -split '\s+'
      if ($Entries.Count -ge 2 -and $Entries[0] -match '^[0-9a-fA-F]{64}$') {
        $PublishedHashes[$Entries[-1].TrimStart('*')] = $Entries[0]
      }
    }

    foreach ($Installer in $this.CurrentState.Installer) {
      $InstallerUrl = [string]$Installer.InstallerUrl
      $AssetName = Split-Path -Path ([uri]$InstallerUrl).AbsolutePath -Leaf
      $ExpectedHash = $PublishedHashes[$AssetName]
      if (-not $ExpectedHash) {
        throw "SHA256SUMS.txt does not list $AssetName."
      }
      $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
      if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
        throw "The downloaded $AssetName does not match the SHA-256 published in SHA256SUMS.txt."
      }
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (en-US), replaced by the changelog anchor below when that section is found.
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
      # The release body is only the generated pull-request summary plus a compare link, so take the
      # change list from the repository-root Keep a Changelog file instead. That file is hard-wrapped
      # inside each entry, so its newlines are soft Markdown breaks rather than rendered line feeds.
      $Changelog = (Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/efij/AgentDFIR/HEAD/CHANGELOG.md') |
        Convert-MarkdownToHtml -Extensions 'advanced'
      $ReleaseNotesTitleNode = $Changelog.SelectSingleNode("/h2[contains(text(), '[$Version]')]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }

        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (en-US). GitHub builds the heading anchor by dropping every character that
        # is not a letter, digit, hyphen or space, then replacing each remaining space individually.
        $Anchor = ($ReleaseNotesTitleNode.InnerText -replace '[^a-zA-Z0-9\-\s]+', '' -replace ' ', '-').ToLower()
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = "https://github.com/efij/AgentDFIR/blob/HEAD/CHANGELOG.md#$Anchor"
        }
      } else {
        $this.Log("No ReleaseNotes (en-US) changelog section for version $Version", 'Warning')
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
