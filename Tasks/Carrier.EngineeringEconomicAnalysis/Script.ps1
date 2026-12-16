param($Context)

$ExportCarrierDownloadPage = Get-DumplingsTaskExport -From '#Carrier' -Key 'CarrierDownloadPage' | ConvertFrom-Html

$Object1 = $ExportCarrierDownloadPage.SelectSingleNode('//tr[contains(./td[1], "Engineering Economic Analysis")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('./td[2]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('./td[3]//a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.SelectSingleNode('./td[4]//a').Attributes['href'].Value
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
