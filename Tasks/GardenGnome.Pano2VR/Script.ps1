param($Context)

$MajorVersion = $Context.Status.Contains('New') ? '7' : $Context.LastState.Version.Split('.')[0]
if ((Invoke-WebRequest -Uri "https://ggnome.com/appcast/pano2vr/$($MajorVersion + 1)/stable" -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $MajorVersion++
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The next major version ${MajorVersion} is available"
}
$Object1 = Invoke-RestMethod -Uri "https://ggnome.com/appcast/pano2vr/${MajorVersion}/stable"
$Object2 = $Object1[0].enclosure.Where({ try { $_.os -eq 'windows64' } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.shortVersionString

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1[0].pubDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1[0].description.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = New-TempFile
  curl -fsSLA $DumplingsInternetExplorerUserAgent -o $InstallerFile $Context.CurrentState.Installer[0].InstallerUrl | Out-Host

  try {
    $Object3 = (curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://ggnome.com/rss.xml' | Join-String -Separator "`n" | ConvertFrom-Xml).rss.channel.item.Where({ $_.title.Contains("Pano2VR $($Context.CurrentState.Version -replace '(\.0+)+$')") }, 'First')

    if ($Object3) {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object3[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
