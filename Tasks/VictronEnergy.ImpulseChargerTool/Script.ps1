param($Context)

$ExportVictronEnergySoftwareCatalog = Get-DumplingsTaskExport -From '#VictronEnergy' -Key 'VictronEnergySoftwareCatalog'
$ExportVictronEnergySoftwareApiPrefix = Get-DumplingsTaskExport -From '#VictronEnergy' -Key 'VictronEnergySoftwareApiPrefix'
$ExportVictronEnergyWebsitePrefix = Get-DumplingsTaskExport -From '#VictronEnergy' -Key 'VictronEnergyWebsitePrefix'

# InstallerUrl
$Software = $ExportVictronEnergySoftwareCatalog.Where({ $_.title -eq 'Impulse PC software' }, 'First')[0]
$Object1 = Invoke-RestMethod -Uri "$($ExportVictronEnergySoftwareApiPrefix)$($Software.id)/"
$Download = $Object1.sections.accordion.links.Where({ $_.label -match 'Impulse PC software' -and $_.url.EndsWith('.zip') }, 'First')[0]

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = Join-Uri $ExportVictronEnergyWebsitePrefix $Download.url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = 'ImpulseSetup.msi'
    }
  )
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  LegacyState = @{ ValidatorField = 'ETag' }
  ReadVersion = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -RelativeFilePath 'ImpulseSetup.msi' -CollisionAction Rename
    try {
      Read-ProductVersionFromMsi -Path (Join-Path $Extracted 'ImpulseSetup.msi')
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
