$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/abedegno/borland-reborn/releases/latest'

# The repository tags each port release as bcc20-v<version>; other tags such as the asset-less
# bcc20-v1.0 announcement release are not this package's version line.
$this.CurrentState.Version = $Object1.tag_name -replace '^bcc20-v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.assets.Where({ $_.name -eq 'bcc20-windows-x86_64.zip' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $this.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # The body opens with a product summary and a Borland-headers notice, so the release notes are
      # the section under the "## Changes" heading. The body carries no download or asset section, so
      # when that heading is missing the whole body is usable as the notes.
      if ($Object1.body) {
        $BodyHtml = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $ChangesTitleNode = $BodyHtml.SelectSingleNode("//h2[starts-with(text(), 'Changes')]")
        if ($ChangesTitleNode) {
          $ReleaseNotesNodes = for ($Node = $ChangesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
          $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        } else {
          $ReleaseNotes = $BodyHtml | Get-TextContent | Format-Text
        }

        if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
          # ReleaseNotes (en-GB)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-GB'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }
        } else {
          $this.Log("No ReleaseNotes (en-GB) for version $($this.CurrentState.Version)", 'Warning')
        }
      }

      # ReleaseNotesUrl (en-GB)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object1.html_url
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
