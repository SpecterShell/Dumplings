param($Context)

# For instance, the application of version 11.0.5.622 will read the file at http://www.dolphinuk.co.uk/updates/EasyReader/11622/file.cat
# If file.cat contains ED11622.exe, it means that there is a new version available
# ED11622.exe is actually the installer of new version, regardless of its file name
$ShortLastVersion = $Context.Status.Contains('New') ? '11622' : ('{0}{3}' -f $Context.LastState.Version.Split('.'))
$Prefix = "http://www.dolphinuk.co.uk/updates/EasyReader/${ShortLastVersion}/"
$PseudoInstallerName = "ED${ShortLastVersion}.exe"

$Object1 = Invoke-RestMethod -Uri (Join-Uri $Prefix 'file.cat')

if (-not $Object1.Contains($PseudoInstallerName)) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$InstallerFile = Get-TempFile -Uri (Join-Uri $Prefix $PseudoInstallerName)

# Version
$Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
$ShortVersion = '{0}_{1}{2}' -f $Context.CurrentState.Version.Split('.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://exdownloads.yourdolphin.com/software/EasyReader/${ShortVersion}/EasyReader_${ShortVersion}.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-RestMethod -Uri (Join-Uri $Prefix 'Whatsnew.txt')

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2 | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
