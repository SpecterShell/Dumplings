$Object1 = Invoke-WebRequest -Uri 'https://download.onlook.com/latest/windows' -Method Head

# Version
$this.CurrentState.Version = [regex]::Match($Object1.Headers.'Content-Disposition'[0], 'Onlook-(\d+(?:\.\d+)+)-x64\.exe').Groups[1].Value

# Installer
$this.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.onlook.com/latest/windows'
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # ReleaseNotesUrl
    $this.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://github.com/onlook-dev/onlook/releases'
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
