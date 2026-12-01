$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://support.lenovo.com/downloads/ladm' -WaitUntil NetworkIdle
  Invoke-PlaywrightJavaScript -Page $Page -Expression '() => JSON.stringify(window.customData.driver.body.DriverDetails)'
} | ConvertFrom-Json

# Version
$this.CurrentState.Version = $Object1.Files.Where({ $_.TypeString -eq 'EXE' }, 'First')[0].Version -replace '^v'

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Files.Where({ $_.TypeString -eq 'EXE' }, 'First')[0].URL
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    try {
      # ReleaseNotesUrl (en-US)
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://support.lenovo.com/downloads/ladm'
      }

      $Object2 = Invoke-WebRequest -Uri 'https://download.lenovo.com/consumer/monitor/lenovo_accessories_and_display_manager_release_notes.txt' | Read-ResponseContent
      $Lines = $Object2 -split "`r?`n"

      $HeaderIndex = -1
      for ($Index = 0; $Index -lt $Lines.Count; $Index++) {
        if ($Lines[$Index] -eq "Win Version: $($this.CurrentState.Version)") {
          $HeaderIndex = $Index
          break
        }
      }
      if ($HeaderIndex -ge 0) {
        for ($Index = $HeaderIndex; $Index -ge 0; $Index--) {
          if ($Lines[$Index] -match '^Date:\s*(\d{1,2}/\d{1,2}/\d{4})') {
            # ReleaseTime
            $this.CurrentState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'M/d/yyyy', [System.Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
            break
          }
        }

        $Body = for ($Index = $HeaderIndex + 1; $Index -lt $Lines.Count -and $Lines[$Index] -notmatch '^Date: '; $Index++) {
          if (-not [string]::IsNullOrWhiteSpace($Lines[$Index])) {
            ($Lines[$Index] -replace "`t", '    ').TrimEnd()
          }
        }
        if ($Body) {
          # ReleaseNotes (en-US)
          $this.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $Body -join "`n"
          }
        } else {
          $this.Log("No ReleaseNotes (en-US) for version $($this.CurrentState.Version)", 'Warning')
        }
      } else {
        $this.Log("No release notes section for version $($this.CurrentState.Version)", 'Warning')
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    $this.InstallerFiles[$this.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $this.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    $this.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromInno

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
