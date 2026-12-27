param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://youniverse.lucanet.com/rest/update/v1/assemblies/'

# The catalog gates every program version on a minimum Software Manager release
# (minLnSwMgrReleaseId); the newest of these that Lucanet publishes on the CDN is the current installer
$ReleaseIds = [System.Collections.Generic.List[string]]::new()
foreach ($Assembly in @($Object1)) {
  $Object2 = Invoke-RestMethod -Uri "https://youniverse.lucanet.com$($Assembly.url)"
  foreach ($Descriptor in @($Object2)) {
    if ($Descriptor.minLnSwMgrReleaseId) { $ReleaseIds.Add($Descriptor.minLnSwMgrReleaseId) }
  }
}

$SortedReleases = @($ReleaseIds | Select-Object -Unique | ForEach-Object {
    if ($_ -match '^(\d{2})(\d{2})\+(\d+)$') {
      [PSCustomObject]@{ Id = $_; SortKey = [long]('{0}{1}{2:d4}' -f $Matches[1], $Matches[2], [int]$Matches[3]) }
    }
  } | Sort-Object -Property SortKey -Descending)

foreach ($Release in $SortedReleases) {
  $InstallerUrl = "https://cdn.lucanet.com/installer/LucaNet.SoftwareManager_Installer_$($Release.Id).msi"
  if ((Invoke-WebRequest -Uri $InstallerUrl -Method Head -SkipHttpErrorCheck).StatusCode -eq 200) {
    break
  }
}

# Version
$Context.CurrentState.Version = $Release.Id

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
