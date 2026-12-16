function ConvertTo-DellCatalogProjection {
  param(
    [Parameter(Mandatory)][xml]$CatalogXml,
    [Parameter(Mandatory)][string]$XPathTemplate,
    [Parameter(Mandatory)][string]$NamespaceUri,
    [Parameter(Mandatory)][string[]]$ComponentIds
  )

  $Projected = [ordered]@{}
  foreach ($ComponentId in $ComponentIds) {
    $Node = $CatalogXml | Select-Xml -XPath ($XPathTemplate -f $ComponentId) -Namespace @{ dm = $NamespaceUri } | Select-Object -ExpandProperty 'Node' -Last 1
    if ($null -eq $Node) { continue }
    $Projected[$ComponentId] = [ordered]@{
      vendorVersion = [string]$Node.vendorVersion
      path          = [string]$Node.path
      dateTime      = [string]$Node.dateTime
      releaseID     = [string]$Node.releaseID
      Cryptography  = [ordered]@{
        Hash = @(
          foreach ($HashNode in @($Node.Cryptography.Hash)) {
            if ($null -ne $HashNode) {
              [ordered]@{
                algorithm = [string]$HashNode.algorithm
                '#text'   = [string]$HashNode.'#text'
              }
            }
          }
        )
      }
    }
  }
  return $Projected
}

$IndexCabPath = Get-TempFile -Uri 'https://downloads.dell.com/catalog/CatalogIndexPC.cab'
expand.exe -R $IndexCabPath | Out-Host
$Index = Join-Path $IndexCabPath '..' 'CatalogIndexPC.xml' | Get-Item | Get-Content -Raw | ConvertFrom-Xml

# Catalog #1
$Model = $Global:DumplingsSecret.DellModel
$CatalogCabUri = 'https://downloads.dell.com/' + $Index.ManifestIndex.GroupManifest.Where({ $_.SupportedSystems.Brand.Model.systemID -eq $Model }, 'First')[0].ManifestInformation.path
$CatalogName = (Split-Path -Path $CatalogCabUri -Leaf) -replace '\.cab$', '.xml'
$CatalogCabPath = Get-TempFile -Uri $CatalogCabUri
expand.exe -R $CatalogCabPath | Out-Null
$DellCatalogXml = Join-Path $CatalogCabPath '..' $CatalogName | Get-Item | Get-Content -Raw | ConvertFrom-Xml

# Catalog #2
$Model2 = $Global:DumplingsSecret.DellModel2
$Catalog2CabUri = 'https://downloads.dell.com/' + $Index.ManifestIndex.GroupManifest.Where({ $_.SupportedSystems.Brand.Model.systemID -eq $Model2 }, 'First')[0].ManifestInformation.path
$Catalog2Name = (Split-Path -Path $Catalog2CabUri -Leaf) -replace '\.cab$', '.xml'
$Catalog2CabPath = Get-TempFile -Uri $Catalog2CabUri
expand.exe -R $Catalog2CabPath | Out-Null
$DellCatalog2Xml = Join-Path $Catalog2CabPath '..' $Catalog2Name | Get-Item | Get-Content -Raw | ConvertFrom-Xml

# Precedence Catalog
$PrecedenceCatalogCabPath = Get-TempFile -Uri 'https://dellupdater.dell.com/non_du/ClientService/Catalog/Platform/PrecedenceCatalog.cab'
expand.exe -R $PrecedenceCatalogCabPath | Out-Host
$DellPrecedenceCatalogXml = Join-Path $PrecedenceCatalogCabPath '..' 'PrecedenceCatalog.xml' | Get-Item | Get-Content -Raw | ConvertFrom-Xml

Publish-DumplingsTaskExport -Data ([ordered]@{
  DellCatalog           = ConvertTo-DellCatalogProjection -CatalogXml $DellCatalogXml -XPathTemplate '/dm:Manifest/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="{0}"]' -NamespaceUri $DellCatalogXml.Manifest.xmlns -ComponentIds @('23400', '107174', '114288')
  DellCatalog2          = ConvertTo-DellCatalogProjection -CatalogXml $DellCatalog2Xml -XPathTemplate '/dm:Manifest/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="{0}"]' -NamespaceUri $DellCatalog2Xml.Manifest.xmlns -ComponentIds @('113762', '113763', '114670')
  DellPrecedenceCatalog = ConvertTo-DellCatalogProjection -CatalogXml $DellPrecedenceCatalogXml -XPathTemplate '/dm:Precedence/dm:Demoted/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="{0}"]' -NamespaceUri $DellPrecedenceCatalogXml.Precedence.xmlns -ComponentIds @('23400', '107174')
})
