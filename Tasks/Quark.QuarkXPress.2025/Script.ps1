param($Context)

$Object1 = $Global:DumplingsStorage.QuarkApps.ProductsRegister.ProductType.Where({ $_.Type -eq 'Updates' }, 'First')[0].ProductDetails.Where({ $_.ProductCode -eq 'com.quark.QuarkXPress.21' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.PackageCode

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.PayloadID
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.PublishDate | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.UpdateDescription.en.Desc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
