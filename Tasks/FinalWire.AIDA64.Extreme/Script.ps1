param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.aida64.com/update/' -Body @{
  pt = 'a64xe'
  pb = $Context.Status.Contains('New') ? '7.70.7500' : $Context.LastState.Version
  pi = 'exe'
  pl = 'en'
  ov = '0'
  ob = '26000'
  cp = '0'
}
$Object2 = $Object1.SelectSingleNode('aida64/releasepack[last()]')

# Version
$Context.CurrentState.Version = $Object2.version

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = "https://download.aida64.com/aida64extreme$($Context.CurrentState.Version.Split('.')[0..1] -join '').exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://download.aida64.com/aida64extreme$($Context.CurrentState.Version.Split('.')[0..1] -join '').zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.wnew.item | Format-Text
    }

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.timestamp | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://www.aida64.com/news'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl

    if ($ReleaseNotesUrlLink = $Object2.Links.Where({ try { $_.outerHTML.Contains("v$($Context.CurrentState.Version.Split('.')[0..1] -join '.')") } catch {} }, 'First')) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = Join-Uri $ReleaseNotesUrl $ReleaseNotesUrlLink[0].href
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
