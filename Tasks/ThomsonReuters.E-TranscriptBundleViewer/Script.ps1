param($Context)

$Prefix = 'https://www.thomsonreuters.com/en-us/help/legal-products-software-downloads'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@data-prop-page-title="Legal products software downloads"]')
$Object3 = $Object2.Attributes['data-prop-table-data-props'].DeEntitizeValue | ConvertFrom-Json
$Object4 = $Object3.Where({ $_.tableData[0].value -eq 'E-Transcript Bundle Viewer' }, 'First')[0]
# $Object5 = Invoke-RestMethod -Uri "$($Object2.Attributes['data-prop-file-download-url'].DeEntitizeValue)/files/download/$([uri]::EscapeDataString($Object4.tableData[3].link))" -Headers @{
#   Referer       = 'https://www.thomsonreuters.com/'
#   Authorization = 'Bearer thomson-reuters-help-center-external-user'
# }

# # Installer
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerUrl = $Object5.url
# }
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object4.tableData[3].link
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object4.tableData[1].value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
