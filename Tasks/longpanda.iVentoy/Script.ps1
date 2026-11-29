$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/ventoy/PXE/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($this.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Installer
# One release publishes the Linux x86_64 and ARM64 tarballs and a Pro trial alongside the Windows
# build, and only the Free Edition is distributed publicly. The name embeds the tag-derived version,
# so match the exact asset name rather than a loose suffix or architecture filter.
$AssetZip = $Object1.assets.Where({ $_.name -eq "iventoy-$($this.CurrentState.Version)-win64-free.zip" }, 'First')[0]
if (-not $AssetZip) {
  throw "The latest release does not provide iventoy-$($this.CurrentState.Version)-win64-free.zip."
}
$InstallerUrl = $AssetZip.browser_download_url | ConvertTo-UnescapedUri
$this.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Required installer evidence stays outside try/catch so a missing checksum or a hash mismatch
    # fails the task instead of silently publishing an unverified URL.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl

    $ChecksumAsset = $Object1.assets.Where({ $_.name -eq 'sha256.txt' }, 'First')[0]
    if (-not $ChecksumAsset) {
      throw 'The latest release does not provide sha256.txt.'
    }

    # Publisher format is one "<digest>  ./<archive name>" line per artifact. Locate the digest by
    # shape and take the filename from the final field so a column order or path style change in a
    # later release does not break the lookup.
    $ExpectedHash = $null
    $ChecksumFile = Get-TempFile -Uri ($ChecksumAsset.browser_download_url | ConvertTo-UnescapedUri)
    foreach ($Line in ([string](Get-Content -LiteralPath $ChecksumFile -Raw) | Split-LineEndings)) {
      $Entries = $Line -split '\s+'
      $CandidateHash = $Entries.Where({ $_ -match '^[0-9a-fA-F]{64}$' }, 'First')[0]
      if (-not $CandidateHash) { continue }
      $EntryName = (($Entries[-1] -replace '^\*', '') -split '[\\/]') | Select-Object -Last 1
      if ($EntryName -eq $AssetZip.name) {
        $ExpectedHash = $CandidateHash
        break
      }
    }
    if (-not $ExpectedHash) {
      throw "sha256.txt does not list $($AssetZip.name)."
    }
    if ((Get-FileHash -LiteralPath $InstallerFile -Algorithm SHA256).Hash -ine $ExpectedHash) {
      throw "The downloaded $($AssetZip.name) does not match the SHA-256 published in sha256.txt."
    }

    # The archive is a portable payload directory, and its root has changed shape before
    # (iventoy-1.0.41 versus the current iventoy), so read the nested path back from the verified ZIP
    # instead of assuming it. InstallService.bat registers a Windows service and is never the
    # nested installer.
    $Archive = Get-InstallerArchive -Path $InstallerFile
    try {
      $NestedExe = @(Get-InstallerArchiveEntry -Archive $Archive).Where({
        ((($_.Key -split '[\\/]') | Select-Object -Last 1) -ceq 'iVentoy_64.exe')
      })
    } finally {
      $Archive.Dispose()
    }
    if ($NestedExe.Count -ne 1) {
      throw "The verified archive contains $($NestedExe.Count) iVentoy_64.exe entries, expected exactly one."
    }
    $this.CurrentState.Installer[0].NestedInstallerFiles = @([ordered]@{
      RelativeFilePath = ((($NestedExe[0].Key -split '[\\/]') | Where-Object { $_ }) -join '\')
    })

    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = [string]$Object1.html_url
      }

      if ([string]::IsNullOrWhiteSpace($Object1.body)) {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
      } else {
        # Every iVentoy release body repeats the same Ventoy-versus-iVentoy disclaimer, its
        # comparison table, and an '=' rule before the change list, then closes with a homepage
        # pointer that carries no change. Keep only what follows the Changelog marker.
        $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $InChangelog = $false
        $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
        foreach ($Node in $ReleaseNotesObject.ChildNodes) {
          $NodeText = [string]$Node.InnerText
          if (-not $InChangelog) {
            if ($NodeText -match '^\s*Changelog\s*:\s*$') { $InChangelog = $true }
            continue
          }
          if ($NodeText -match '^\s*=+\s*$') { continue }
          if ($Node.SelectNodes('.//a[not(normalize-space(@href))]')) { continue }
          if ($NodeText -match '^\s*(For details|Please refer|See details)\b') { continue }
          $ReleaseNotesNodes.Add($Node)
        }

        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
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
