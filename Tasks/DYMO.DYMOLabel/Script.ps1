param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.DYMOApps.records.Where({ $_.software -eq 'DYMO Label Software' -and $_.osVersion -eq 'Windows 11' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile -Name 'DYMO Label.msi'
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerInfo.DisplayVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
