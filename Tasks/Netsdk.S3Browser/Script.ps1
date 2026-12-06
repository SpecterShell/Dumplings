param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://s3browser.com/download.aspx'

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, '(\d+(-\d+)+)').Groups[1].Value.Replace('-', '.')

$Context.CurrentState.Installer += $InstallerMSI = [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}
$VersionMSI = [regex]::Match($InstallerMSI.InstallerUrl, '(\d+(-\d+)+)').Groups[1].Value.Replace('-', '.')

if ($VersionEXE -ne $VersionMSI) {
  Write-DumplingsTaskLog -Context $Context -Message "EXE version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "MSI version: ${VersionMSI}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionEXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://s3browser.com/rss.xml').Where({ $_.title.Contains($Context.CurrentState.Version) }, 'First')

    if ($Object2) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      $ReleaseNotesObject = $Object2[0].description | ConvertFrom-Html
      # Remove download link
      $ReleaseNotesObject.SelectSingleNode('.//a[contains(., "Download S3 Browser") or contains(., "Download CS Browser")]')?.Remove()
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
