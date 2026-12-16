$Export_VictronEnergyWebsitePrefix = 'https://www.victronenergy.com'
$Export_VictronEnergySoftwareApiPrefix = 'https://www-api.victronenergy.com/www2-api/v1/software/'

$Catalog = [System.Collections.Generic.List[object]]::new()
$Page = $Export_VictronEnergySoftwareApiPrefix
while ($Page) {
  $Object1 = Invoke-RestMethod -Uri $Page
  $Catalog.AddRange([object[]]@($Object1.results))
  $Page = $Object1.next
}

$Export_VictronEnergySoftwareCatalog = $Catalog

Publish-DumplingsTaskExport -Data ([ordered]@{
  VictronEnergyWebsitePrefix = $Export_VictronEnergyWebsitePrefix
  VictronEnergySoftwareApiPrefix = $Export_VictronEnergySoftwareApiPrefix
  VictronEnergySoftwareCatalog = $Export_VictronEnergySoftwareCatalog
})