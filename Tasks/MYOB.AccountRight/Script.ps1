param($Context)

$ExportMYOBApps = Get-DumplingsTaskExport -From '#MYOB' -Key 'MYOBApps'

$Object1 = $ExportMYOBApps.items.Where({ $_.fields.product -eq 'AccountRight MSI' -and -not $_.fields.version.Contains('AddOn Connector') }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.fields.version, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.fields.installerLink
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
