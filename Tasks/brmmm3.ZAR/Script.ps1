$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/brmmm3/zar-rs/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# Every versioned release ships a baseline and an x86-64-v3 suite installer per architecture. Only the
# baseline is packaged, so the exact `-windows-<arch>-setup.exe` suffix rejects the `-setup-v3.exe`
# variant, and the archive prefix and the executable extension are tested as separate predicates.
$Asset = $Object1.assets.Where({ $_.name.StartsWith('zar-rs-') -and $_.name.EndsWith('-windows-x64-setup.exe') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Asset = $Object1.assets.Where({ $_.name.StartsWith('zar-rs-') -and $_.name.EndsWith('-windows-arm64-setup.exe') }, 'First')[0]
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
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
      # The release body only carries a generated compare link, so the repository changelog supplies
      # the text. Its heading is `## <version> - <date>`, and the section ends at the next `## ` heading.
      $Lines = (Invoke-WebRequest -Uri "https://raw.githubusercontent.com/brmmm3/zar-rs/$($Object1.tag_name)/CHANGELOG.md" -UseBasicParsing).Content -split "`r?`n"
      $Heading = $Lines | Select-String -Pattern ("^## " + [regex]::Escape($this.CurrentState.Version) + '(?:\s|$)') | Select-Object -First 1
      $Start = $Heading.LineNumber - 1
      $Tail = @($Lines[($Start + 1)..($Lines.Count - 1)])
      $Next = ($Tail | Select-String -Pattern '^## ' | Select-Object -First 1).LineNumber
      $Section = if ($Next) { @($Tail[0..($Next - 2)]) } else { $Tail }
      if (-not $Section) { throw 'No changelog section found for the released version' }

      # ReleaseNotes (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($Section -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis' | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      # GitHub builds the heading anchor by lower-casing it, dropping punctuation and turning spaces into hyphens.
      $Anchor = (($Heading.Line -replace '^#+\s+', '').ToLowerInvariant() -replace '[^a-z0-9 -]', '' -replace ' ', '-')
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/brmmm3/zar-rs/blob/HEAD/CHANGELOG.md#$Anchor"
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
