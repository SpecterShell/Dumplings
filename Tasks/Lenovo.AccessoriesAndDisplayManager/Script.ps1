param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://support.lenovo.com/downloads/ladm' -WaitUntil NetworkIdle
  Invoke-PlaywrightJavaScript -Page $Page -Expression '() => JSON.stringify(window.customData.driver.body.DriverDetails)'
} | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.Files.Where({ $_.TypeString -eq 'EXE' }, 'First')[0].Version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Files.Where({ $_.TypeString -eq 'EXE' }, 'First')[0].URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://support.lenovo.com/downloads/ladm'
    }

    $Object2 = Invoke-WebRequest -Uri 'https://download.lenovo.com/consumer/monitor/lenovo_accessories_and_display_manager_release_notes.txt' | Read-ResponseContent
    $Lines = $Object2 -split "`r?`n"

    $HeaderIndex = -1
    for ($Index = 0; $Index -lt $Lines.Count; $Index++) {
      if ($Lines[$Index] -eq "Win Version: $($TaskUpdate.CandidateState.Version)") {
        $HeaderIndex = $Index
        break
      }
    }
    if ($HeaderIndex -ge 0) {
      for ($Index = $HeaderIndex; $Index -ge 0; $Index--) {
        if ($Lines[$Index] -match '^Date:\s*(\d{1,2}/\d{1,2}/\d{4})') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'M/d/yyyy', [System.Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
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
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Body -join "`n"
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes section for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
