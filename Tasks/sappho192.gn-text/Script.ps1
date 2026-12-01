# gn-text is a GoReleaser project that ships Windows archives only: one zip per architecture with a
# single gn-text.exe inside, plus a release-wide checksums file. The release tag is the version, and
# the asset names embed it, so the archive URLs stay version-qualified.
$Object = Invoke-GitHubApi -Uri 'https://api.github.com/repos/sappho192/gn-text/releases/latest'

# Version
$this.CurrentState.Version = [string]$Object.tag_name -replace '^v'
$Version = $this.CurrentState.Version

$ChecksumAsset = $Object.assets.Where({ $_.name -eq "gn-text_${Version}_checksums.txt" }, 'First')[0]
if (-not $ChecksumAsset) {
  throw "Release $($Object.tag_name) has no gn-text_${Version}_checksums.txt."
}
$Checksums = Invoke-RestMethod -Uri ($ChecksumAsset.browser_download_url | ConvertTo-UnescapedUri)

$ExpectedHashes = [ordered]@{}
foreach ($Line in ($Checksums -split "`r?`n")) {
  $Match = [regex]::Match($Line.Trim(), '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)$')
  if ($Match.Success) {
    $ExpectedHashes[$Match.Groups['name'].Value] = $Match.Groups['hash'].Value.ToLowerInvariant()
  }
}
if ($ExpectedHashes.Count -eq 0) {
  throw "gn-text_${Version}_checksums.txt has no parseable SHA256 entries."
}

function Select-GnTextAsset {
  param([string]$Name)

  $Asset = $Object.assets.Where({ $_.name -eq $Name }, 'First')[0]
  if (-not $Asset) {
    throw "Release $($Object.tag_name) does not publish $Name."
  }
  if (-not $ExpectedHashes.Contains($Name)) {
    throw "gn-text_${Version}_checksums.txt has no entry for $Name."
  }

  return [pscustomobject]@{
    Url    = $Asset.browser_download_url | ConvertTo-UnescapedUri
    Sha256 = $ExpectedHashes[$Name]
  }
}

$X64 = Select-GnTextAsset -Name "gn-text_${Version}_windows_amd64.zip"
$Arm64 = Select-GnTextAsset -Name "gn-text_${Version}_windows_arm64.zip"

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'gn-text.exe'; PortableCommandAlias = 'gn-text' })
  Commands      = @('gn-text')
  InstallerUrl  = $X64.Url
}
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'gn-text.exe'; PortableCommandAlias = 'gn-text' })
  Commands      = @('gn-text')
  InstallerUrl  = $Arm64.Url
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Compare each download against the publisher's own checksums before manifest generation reuses
    # the cached archive for hashing and nested-portable analysis.
    foreach ($Probe in @(
        @{ Name = "gn-text_${Version}_windows_amd64.zip"; Spec = $X64 },
        @{ Name = "gn-text_${Version}_windows_arm64.zip"; Spec = $Arm64 }
      )) {
      $this.InstallerFiles[$Probe.Spec.Url] = $InstallerFile = Get-TempFile -Uri $Probe.Spec.Url
      $Actual = (Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($Actual -ne $Probe.Spec.Sha256) {
        throw "$($Probe.Name) is $Actual but gn-text_${Version}_checksums.txt publishes $($Probe.Spec.Sha256)."
      }
    }

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotes. The body is GoReleaser's generated commit list, and only the subject lines
      # describe product changes, so the leading hashes are dropped and the survivors become bullets.
      $Subjects = @([regex]::Matches([string]$Object.body, '(?m)^\s*\*\s+[0-9a-f]{7,40}\s+(?<subject>\S.*)$') |
        ForEach-Object { $_.Groups['subject'].Value.Trim() } |
        Where-Object { $_ })
      if ($Subjects.Count -eq 0) {
        throw 'The release body has no change entries left after removing commit hashes.'
      }

      # ReleaseNotes
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($Subjects | ForEach-Object { "- $_" }) -join "`n"
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object.html_url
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
