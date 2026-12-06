param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://customerconnect.omnissa.com/channel/public/api/v1.0/products/getRelatedDLGList?category=virtual_desktop_and_apps&product=omnissa_horizon_clients&version=8&dlgType=PRODUCT_BINARY').dlgEditionsLists.Where({ $_.name -eq 'Omnissa Horizon Client for Windows' }, 'First')[0].dlgList
$Object2 = Invoke-RestMethod -Uri "https://customerconnect.omnissa.com/channel/public/api/v1.0/dlg/details?downloadGroup=$($Object1.code)&productId=$($Object1.productId)&rPId=$($Object1.releasePackageId)"

# Version
$Context.CurrentState.Version = $Object2.downloadFiles[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.downloadFiles[0].thirdPartyDownloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.downloadFiles[0].releaseDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object3 = Invoke-RestMethod -Uri "https://customerconnect.omnissa.com/channel/public/api/v1.0/products/getDLGHeader?downloadGroup=$($Object1.code)&productId=$($Object1.productId)"
    $Object4 = $Object3.dlg.documentation | ConvertTo-HtmlDecodedText | ConvertFrom-Html

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object4.SelectSingleNode('//a').Attributes['href'].DeEntitizeValue
    }

    $Object5 = curl -fsSLA $DumplingsInternetExplorerUserAgent $ReleaseNotesUrl | Join-String -Separator "`n" | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object5.SelectSingleNode('.//div[contains(@class, "doc-body")]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
