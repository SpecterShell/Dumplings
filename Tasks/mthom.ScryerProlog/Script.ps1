$Object1 = Invoke-WebRequest -Uri 'https://www.scryer.pl/'

# Version
$this.CurrentState.Version = [regex]::Match($Object1.Content, 'The latest version of Scryer Prolog is\s*<strong>(\d+(?:\.\d+)+)</strong>').Groups[1].Value

# Installer
$this.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object1.Content, 'href="(https://scryerprologrelease\.blob\.core\.windows\.net/[^"]*windows[^"]*\.zip)"').Groups[1].Value | ConvertTo-UnescapedUri
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # ReleaseNotesUrl
    $this.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://github.com/mthom/scryer-prolog/releases'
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
