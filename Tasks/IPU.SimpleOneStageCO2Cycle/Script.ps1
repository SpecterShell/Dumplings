$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.ipu.dk/products/co2-cycles-application/' -WaitUntil 'NetworkIdle'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

$InstallerLink = $Object1.Where({ try { $_.href -match '\.crdownload$' } catch {} }, 'First')[0]

# Version
$this.CurrentState.Version = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$this.CurrentState.RealVersion = '{0}.{1}{2}' -f $this.CurrentState.Version.Split('.')

# Installer
$this.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerLink.href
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
