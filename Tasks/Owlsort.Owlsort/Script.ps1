$Feed = Invoke-RestMethod -Uri 'https://dl.owlsort.com/windows/releases.win.json'
$Full = @($Feed.Assets) | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'OwlsortApp' } | Select-Object -First 1

# Version
$this.CurrentState.Version = $Full.Version

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://dl.owlsort.com/windows/Owlsort-$($this.CurrentState.Version)-win-Setup.exe"
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      $ReleaseNotesObject = $Full.NotesMarkdown | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak'
      $ZhNodes = [Collections.Generic.List[object]]::new()
      $EnNodes = [Collections.Generic.List[object]]::new()
      $InEnglish = $false
      foreach ($Node in $ReleaseNotesObject.ChildNodes) {
        if ($Node.Name -eq 'hr') {
          $InEnglish = $true
          continue
        }
        if ($InEnglish) { $EnNodes.Add($Node) } else { $ZhNodes.Add($Node) }
      }

      # ReleaseNotes (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $EnNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotes (zh-CN)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ZhNodes | Get-TextContent | Format-Text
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
