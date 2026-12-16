param($Context)

$ExportLANCOMDownloadPage = Get-DumplingsTaskExport -From '#LANCOM' -Key 'LANCOMDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportLANCOMDownloadPage.Links.Where({ try { $_.href.Contains('Wireless-ePaper-Server') -and $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version -replace '(?<=^|\.)0+'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ExportLANCOMDownloadPage.Links.Where({ try { $_.href.EndsWith('.pdf') -and $_.href.Contains('RN') -and $_.href.Contains('Wireless-ePaper-Server') } catch {} }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
