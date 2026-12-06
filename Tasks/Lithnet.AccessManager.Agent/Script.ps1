param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://packages.lithnet.io/manifests/products.json'
$Object2 = Invoke-RestMethod -Uri "https://packages.lithnet.io/$($Object1.Products.Where({ $_.Id -eq 'access-manager' }, 'First')[0].ReleaseLines[0].Components.Where({ $_.Id -eq 'agent' }, 'First')[0].Artifacts.Where({ $_.Id -eq 'agent-win-x64' }, 'First')[0].ManifestPath)/prod.manifest.json.lnk"
$VersionX64 = $Object2.CurrentVersion
$Object3 = Invoke-RestMethod -Uri "https://packages.lithnet.io/$($Object1.Products.Where({ $_.Id -eq 'access-manager' }, 'First')[0].ReleaseLines[0].Components.Where({ $_.Id -eq 'agent' }, 'First')[0].Artifacts.Where({ $_.Id -eq 'agent-win-arm64' }, 'First')[0].ManifestPath)/prod.manifest.json.lnk"
$VersionARM64 = $Object3.CurrentVersion

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionARM64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://packages.lithnet.io/$($Object2.Assets.Where({ $_.Description -eq 'Windows Agent MSI' }, 'First')[0].Uri)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msi'
  InstallerUrl  = "https://packages.lithnet.io/$($Object3.Assets.Where({ $_.Description -eq 'Windows Agent MSI' }, 'First')[0].Uri)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
