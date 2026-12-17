param($Context)

$Object1 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://marcedit.reeset.net/software/update75.php').RawContentStream)
try {
  # Version
  $Context.CurrentState.Version = $Object1.ReadLine().Trim()
  $ShortVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

  $Object2 = Invoke-WebRequest -Uri 'https://marcedit.reeset.net/downloads'

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerType          = 'exe'
    InstallerUrl           = $Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('User_Install') } catch {} }, 'First')[0].href
    AppsAndFeaturesEntries = @(
      [ordered]@{
        DisplayName = "MarcEdit ${ShortVersion} (User) User Installation (Self Contained)"
      }
    )
  }

  $Object3 = Invoke-WebRequest -Uri 'https://marcedit.reeset.net/managing-marcedit-installations'

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerType = 'msi'
    InstallerUrl  = $Object3.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
  }

  $TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
  if ($TaskUpdate.NeedsMetadata) {
    try {
      if (-not $Object1.EndOfStream) {
        $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
        while (-not $Object1.EndOfStream) {
          $String = $Object1.ReadLine()
          if ($String -match '^\d+(\.\d+)+$') {
            break
          } elseif ($String.Contains('PCode')) {
            continue
          } elseif ($String -match 'Updated: (\d{1,2}/\d{1,2}/20\d{2})') {
            # ReleaseTime
            $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'M/d/yyyy', $null).ToString('yyyy-MM-dd')
          } else {
            $ReleaseNotesObjects.Add($String)
          }
        }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObjects | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
} finally {
  $Object1.Close()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
