param($Context)

$Object1 = @"
<xml>
$((Invoke-WebRequest -Uri 'https://www.jetScreenshot.com/getnews.php' -Method Post -Body @{ UserID = '' } | Read-ResponseContent -Encoding 'windows-1252').Replace('<br>', "`n"))
</xml>
"@ | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.xml.LASTVERSION

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://jetscreenshot.com/jetScreenshot-setup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.xml.NEWFEATURES | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
