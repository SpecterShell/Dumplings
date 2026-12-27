param($Context)

$ExportNICESoftwareDownloadPage = Get-DumplingsTaskExport -From '#NICESoftware' -Key 'NICESoftwareDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportNICESoftwareDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('nice-dcv-virtual-display') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '-(\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
