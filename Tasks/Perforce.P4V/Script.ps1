param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://updates.perforce.com/static/P4V/P4V.json').versions | Where-Object -Property 'platform' -EQ -Value 'ntx64' | Sort-Object -Property { @([int]$_.major, [int]$_.minor) } -Bottom 1

# Version
$Context.CurrentState.Version = "$($Object1.major -replace '^20').$($Object1.minor)"

# Installer
$Context.CurrentState.Installer += $Installer = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://www.perforce.com/downloads/perforce/r$($Context.CurrentState.Version)/bin.ntx64/p4vinst64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = "https://www.perforce.com/downloads/perforce/r$($Context.CurrentState.Version)/bin.ntx64/p4vinst64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
