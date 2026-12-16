param($Context)

$MajorVersion = 8
if ((Invoke-WebRequest -Uri "https://www.adinstruments.com/LabChart$($MajorVersion + 1)SoftwareUpdateWin.plist" -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $MajorVersion += 1
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Next major version ${MajorVersion} available"
}
$Export_ADInstrumentsApps = Invoke-RestMethod -Uri "https://www.adinstruments.com/LabChart${MajorVersion}SoftwareUpdateWin.plist" | ConvertFrom-PropertyList

# The LabChart 9 catalog drops several device enablers and extensions whose newest
# published builds still come from the LabChart 8 channel, so it is kept separately
$Export_ADInstrumentsApps8 = Invoke-RestMethod -Uri 'https://www.adinstruments.com/LabChart8SoftwareUpdateWin.plist' | ConvertFrom-PropertyList
Publish-DumplingsTaskExport -Data ([ordered]@{
  ADInstrumentsApps = $Export_ADInstrumentsApps
  ADInstrumentsApps8 = $Export_ADInstrumentsApps8
})