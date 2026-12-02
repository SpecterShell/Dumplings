# x64 user
$Object1 = Invoke-RestMethod -Uri 'https://prod.download.desktop.kiro.dev/stable/metadata-win32-x64-user-stable.json'
# x64 machine
$Object2 = Invoke-RestMethod -Uri 'https://prod.download.desktop.kiro.dev/stable/metadata-win32-x64-system-stable.json'
# arm64 user
$Object3 = Invoke-RestMethod -Uri 'https://prod.download.desktop.kiro.dev/stable/metadata-win32-arm64-user-stable.json'
# arm64 machine
$Object4 = Invoke-RestMethod -Uri 'https://prod.download.desktop.kiro.dev/stable/metadata-win32-arm64-system-stable.json'

if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.currentRelease } -Unique).Count -gt 1) {
  $this.Log("Inconsistent versions: x64 user: $($Object1.currentRelease), x64 machine: $($Object2.currentRelease), arm64 user: $($Object3.currentRelease), arm64 machine: $($Object4.currentRelease)", 'Error')
  return
}

# Version
$this.CurrentState.Version = $Object1.currentRelease

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Object1.releases.Where({ $_.updateTo.version -eq $this.CurrentState.Version }, 'First')[0].updateTo.url
}
$this.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = $Object2.releases.Where({ $_.updateTo.version -eq $this.CurrentState.Version }, 'First')[0].updateTo.url
}
$this.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'user'
  InstallerUrl = $Object3.releases.Where({ $_.updateTo.version -eq $this.CurrentState.Version }, 'First')[0].updateTo.url
}
$this.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'machine'
  InstallerUrl = $Object4.releases.Where({ $_.updateTo.version -eq $this.CurrentState.Version }, 'First')[0].updateTo.url
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object2.updateTo.pub_date | Get-Date -Format 'yyyy-MM-dd'
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = 'https://kiro.dev/changelog/ide/'
      }

      # Each release is a row on the changelog index with its notes rendered inline.
      $Object5 = Invoke-WebRequest -Uri $ReleaseNotesUrl -UserAgent $DumplingsBrowserUserAgent | ConvertFrom-Html
      $ReleaseNotesObject = $Object5.SelectSingleNode("//div[contains(@class,'grid') and contains(@class,'last:mb-0')][.//div[contains(@class,'inline-flex')][span[1][normalize-space()='$($this.CurrentState.Version)']]]//article")
      $DetailUrl = if ($ReleaseNotesObject) { Join-Uri $ReleaseNotesUrl $ReleaseNotesObject.SelectSingleNode('.//a[h2]').Attributes['href'].Value }

      if ($ReleaseNotesObject) {
        # Remove "Learn more" links
        $ReleaseNotesObject.SelectNodes('.//a[contains(text(), "Learn more")]').ForEach({ $_.Remove() })
        # Remove anchor links
        $ReleaseNotesObject.SelectNodes('.//a[@class="anchor-link"]').ForEach({ $_.Remove() })
        # Remove "Video unavailable"
        $ReleaseNotesObject.SelectNodes('./*/div[contains(., "Video unavailable")]').ForEach({ $_.Remove() })
        # Remove figures
        $ReleaseNotesObject.SelectNodes('./*/div[figure]').ForEach({ $_.Remove() })
        # Remove buttons
        $ReleaseNotesObject.SelectNodes('.//button[@data-state="open" and count(*)>1]/div[last()]').ForEach({ $_.Remove() })
        $ReleaseNotesObject.SelectNodes('.//div[count(*)=1 and contains(./button/@aria-label, "Copy command")]').ForEach({ $_.Remove() })
        # Remove empty p
        $ReleaseNotesObject.SelectNodes('.//p[not(*) and not(normalize-space())]').ForEach({ $_.Remove() })
        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject.SelectNodes('./div[1]/following-sibling::node()') | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $DetailUrl
        }
      } else {
        $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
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
