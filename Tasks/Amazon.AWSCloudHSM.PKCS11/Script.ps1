param($Context)

$ExportAWSCloudHSMDownloadPage = Get-DumplingsTaskExport -From '#Amazon.AWSCloudHSM' -Key 'AWSCloudHSMDownloadPage'
$ExportAWSCloudHSMDownloadPageObject = Get-DumplingsTaskExport -From '#Amazon.AWSCloudHSM' -Key 'AWSCloudHSMDownloadPageObject'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportAWSCloudHSMDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href -match 'AWSCloudHSMPKCS11' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesTitleNode = ($ExportAWSCloudHSMDownloadPageObject | ConvertFrom-Html).SelectSingleNode("//h2[contains(@id, 'client-version-$($TaskUpdate.CandidateState.Version.Replace('.', '-'))')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -ne 'awsdocs-tabs') {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
