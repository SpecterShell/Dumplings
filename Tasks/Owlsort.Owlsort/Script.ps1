# owlsort.com ships a rolling Windows setup, but the app is a Velopack client: Owlsort.dll calls
# UpdateManager("https://dl.owlsort.com/windows/"), and that base URL serves releases.win.json. The
# feed carries the Windows version and its bilingual notes, and the same version is published as a
# versioned installer, https://dl.owlsort.com/windows/Owlsort-<version>-win-Setup.exe, which serves
# byte-identical content to the rolling Owlsort-win-Setup.exe (same size, SHA256 and ETag for 1.0.14).
# So the version comes from the feed and the installer URL is pinned to that version.
$Feed = Invoke-RestMethod -Uri 'https://dl.owlsort.com/windows/releases.win.json'
$Full = @($Feed.Assets) | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'OwlsortApp' } | Select-Object -First 1
if (-not $Full) {
  throw 'The Velopack feed does not list a Full asset for OwlsortApp.'
}

# Version
$this.CurrentState.Version = [string]$Full.Version
$InstallerUrl = "https://dl.owlsort.com/windows/Owlsort-$($this.CurrentState.Version)-win-Setup.exe"

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  Scope         = 'user'
  InstallerUrl  = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The feed's SHA256 belongs to the Velopack nupkg, not to the setup container, so identity is
    # checked from the downloaded installer: its nuspec version must match the feed version.
    $this.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $InstallerVersion = [string](Get-SquirrelInfo -Path $InstallerFile).Nuspec.Version
    if ($InstallerVersion -ne $this.CurrentState.Version) {
      throw "The Velopack feed reports $($this.CurrentState.Version) but the installer carries $InstallerVersion."
    }


    try {
      # ReleaseNotes. The publisher writes the notes in two languages inside the feed, Chinese first
      # and English after a horizontal rule.
      $Sections = ([string]$Full.NotesMarkdown) -split '(?m)^\s*(?:---+|\*\*\*+)\s*$'
      if ($Sections.Count -lt 2) {
        throw 'The feed release notes are not split into Chinese and English sections.'
      }

      $ZhNotes = $Sections[0].Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak' | Get-TextContent | Format-Text
      $EnNotes = ($Sections[1..($Sections.Count - 1)] -join "`n").Trim() | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak' | Get-TextContent | Format-Text

      if ([string]::IsNullOrWhiteSpace($EnNotes)) {
        throw 'The feed English release notes are empty.'
      }

      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $EnNotes
      }

      if (-not [string]::IsNullOrWhiteSpace($ZhNotes)) {
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNotes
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
