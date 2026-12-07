param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://crystalrich.com/internetoff/version.txt'

$Prefix = 'https://crystalrich.com/internetoff/download.htm'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://blog.crystalrich.com/'
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://blog.crystalrich.com/category/internetoff/feed/').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.') -and -not $_.title.Contains('beta') }, 'First')

    if ($Object2) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2[0].link
      }

      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      $ReleaseNotesObject = $Object2[0].encoded.'#cdata-section' | ConvertFrom-Html
      # Remove download buttons
      $ReleaseNotesObject.SelectNodes('//*[@class="download_buton_container"]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl, ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
