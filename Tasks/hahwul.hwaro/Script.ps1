$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/hahwul/hwaro/releases/latest'

# Version
$this.CurrentState.Version = $Object1.tag_name -replace '^v'

# The release workflow names the Windows binary after the tag, so build it from the version instead of
# filtering the asset list. Only the .exe is a Windows installer; the apk/rpm/deb/tar.gz media are other
# platforms, and sbom.xml is metadata.
$AssetName = "hwaro-$($Object1.tag_name)-windows-x86_64.exe"
$InstallerUrl = "https://github.com/hahwul/hwaro/releases/download/$($Object1.tag_name)/$AssetName"

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  Commands      = @('hwaro')
  InstallerUrl  = $InstallerUrl
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    $this.CurrentState.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # The body ends with a horizontal rule followed by a bare compare link, which is not a change entry.
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes) {
        # ReleaseNotes (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }

        # ReleaseNotesUrl (en-US)
        $this.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object1.html_url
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
