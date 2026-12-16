param($Context)

$ExportVictronEnergySoftwareCatalog = Get-DumplingsTaskExport -From '#VictronEnergy' -Key 'VictronEnergySoftwareCatalog'
$ExportVictronEnergySoftwareApiPrefix = Get-DumplingsTaskExport -From '#VictronEnergy' -Key 'VictronEnergySoftwareApiPrefix'

# Version and InstallerUrl
$Software = $ExportVictronEnergySoftwareCatalog.Where({ $_.title -eq 'Victron Global Remote Configuration tool' }, 'First')[0]
$Object1 = Invoke-RestMethod -Uri "$($ExportVictronEnergySoftwareApiPrefix)$($Software.id)/"
$Download = $Object1.sections.accordion.links.Where({ $_.label -match 'VGR Configure' -and $_.url.EndsWith('.msi') }, 'First')[0]

$Context.CurrentState.Version = [regex]::Match($Download.label, '^\(([^)]+)\)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Download.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
