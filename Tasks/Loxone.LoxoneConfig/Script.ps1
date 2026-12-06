param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.loxone.com/updatecheck.xml'

# Version
$Context.CurrentState.Version = $Object1.Miniserversoftware.Release.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Miniserversoftware.Release.Path | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'LoxoneConfigSetup.exe' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'LoxoneConfigSetup.exe'
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://www.loxone.com/enen/support/changelog-config/' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//*[contains(@class, 'et_pb_toggle_title') and contains(text(), '$($Context.CurrentState.Version -replace '0+(?!\.|$)')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::*[contains(@class, "et_pb_toggle_content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
