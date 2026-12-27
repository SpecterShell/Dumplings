param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.snelstart.nl/snelstart-download'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'SnelStart(\d+)_v(\d+(?:\.\d+))' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = "$($Matches[1]).$($Matches[2])"

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile -Name 'SnelStart.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
