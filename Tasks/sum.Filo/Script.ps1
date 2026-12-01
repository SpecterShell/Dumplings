# Version
$this.CurrentState.Version = (Invoke-WebRequest -Uri 'https://filoapp.dev/download/Filo-Setup-x64.exe.version' | Read-ResponseContent).Trim()

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://filoapp.dev/download/Filo-Setup-x64.exe'
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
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
