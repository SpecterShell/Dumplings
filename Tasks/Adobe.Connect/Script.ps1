param($Context)

$ExportAdobeConnect = Get-DumplingsTaskExport -From '#Adobe.Connect' -Key 'AdobeConnect'

$InstallerUrl = Get-RedirectedUrl1st -Uri 'https://www.adobe.com/go/Connect11AppStandalone' -Method GET

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(20\d+(_\d+)+)').Groups[1].Value.Replace('_', '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture           = 'x64'
  InstallerType          = 'exe'
  InstallerUrl           = $InstallerUrl
  AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayVersion = "$($Context.CurrentState.Version).64"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportAdobeConnect) -and $ExportAdobeConnect.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportAdobeConnect[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
