param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://downloads.druva.com/insync/js/data.json').Where({ $_.title -eq 'Windows AD/LDAP Connector' }, 'First')[0].installerDetails[0]

# Version
$Context.CurrentState.Version = $Object1.installerVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
