param($Context)

$Object1 = Invoke-WebRequest -Uri $Global:DumplingsStorage.AGTEKAppInstallerSource.components.revealclassify.appinstaller | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.MainPackage.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.AGTEKAppInstallerSource.components.revealclassify.msix
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = Join-Uri 'https://agtek.com/services-support/product-downloads/' $Global:DumplingsStorage.AGTEKDownloadPage.SelectSingleNode('//tr[contains(./td[@class="td-filename"], "Version Notes") and contains(./td[@class="td-filename"], "Reveal Classify")]/td[@class="td-button"]/a').Attributes['href'].Value
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
