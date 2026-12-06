param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://version.qgis.org/version.json'

# Version
$Context.CurrentState.Version = "$($Object1.ltr.major).$($Object1.ltr.minor).$($Object1.ltr.patch)-$($Object1.ltr.binary)"

# RealVersion
$Context.CurrentState.RealVersion = "$($Object1.ltr.major).$($Object1.ltr.minor).$($Object1.ltr.patch)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://qgis.org/downloads/QGIS-OSGeo4W-$($Object1.ltr.major).$($Object1.ltr.minor).$($Object1.ltr.patch)-$($Object1.ltr.binary).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ltr.date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
