param($Context)

$ExportDYMOApps = Get-DumplingsTaskExport -From '#DYMO' -Key 'DYMOApps'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportDYMOApps.records.Where({ $_.software -eq 'DYMO Label Software' -and $_.osVersion -eq 'Windows 11' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile -Name 'DYMO Label.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
