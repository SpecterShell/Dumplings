param($Context)

$ExportCardExchangeDownloadPage = Get-DumplingsTaskExport -From '#CardExchange' -Key 'CardExchangeDownloadPage' | ConvertFrom-Html

$Object1 = $ExportCardExchangeDownloadPage.SelectSingleNode('//tr[contains(@class, "fs-table-row") and contains(./td[contains(@class, "fs-table-title")]//div[contains(@class, "el-title")], "CardExchange® PriceTag")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('./td[contains(@class, "fs-table-text_1")]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl1st -Uri $Object1.SelectSingleNode('.//a[contains(@class, "el-link")]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.SelectSingleNode('./td[contains(@class, "fs-table-text_3")]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Failed to parse release date'
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $ReleaseNotesPage = Invoke-WebRequest -Uri 'https://cardexchangeid.com/support/information/release-notes' | ConvertFrom-Html
    $ReleaseNotesNode = $ReleaseNotesPage.SelectSingleNode("//div[contains(@id, 'module-') and contains(.//strong, 'CardExchange® PriceTag')]//div[contains(@class, 'fs-changelog') and contains(.//h3[contains(@class, 'el-version')], '$($TaskUpdate.CandidateState.RealVersion)')]")
    if ($ReleaseNotesNode) {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectNodes('./ul/li').ForEach({ "[$($_.SelectSingleNode('.//div[contains(@class, "el-label")]').InnerText)] $($_.SelectSingleNode('.//div[contains(@class, "el-content")]').InnerText)" }) | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
