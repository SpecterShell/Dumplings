param($Context)

# Version and InstallerUrl
$Software = $Global:DumplingsStorage.VictronEnergySoftwareCatalog.Where({ $_.title -eq 'VE Data Control Setup' }, 'First')[0]
$Object1 = Invoke-RestMethod -Uri "$($Global:DumplingsStorage.VictronEnergySoftwareApiPrefix)$($Software.id)/"
$Download = $Object1.sections.accordion.links.Where({ $_.label -match 'VE Data Control Setup' -and $_.url.EndsWith('.zip') }, 'First')[0]

$Context.CurrentState.Version = [regex]::Match($Download.label, '^\(([^)]+)\)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [System.Uri]::new((Join-Uri $Global:DumplingsStorage.VictronEnergyWebsitePrefix $Download.url)).AbsoluteUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
