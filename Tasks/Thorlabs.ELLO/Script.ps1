param($Context)

$Query = @'
query {
  slugInfo(
    slug: "software-pages/ELL"
    cultureName: "en-US"
    storeId: "Thorlabs-Website"
  ) {
    entityInfo {
      id
    }
  }
}
'@
$Object1 = Invoke-RestMethod -Uri 'https://www.thorlabs.com/graphql' -Method Post -Body (@{ query = $Query } | ConvertTo-Json -Compress) -ContentType 'application/json'

$Query = @"
query {
  page(
    storeId: "Thorlabs-Website"
    id: "$($Object1.data.slugInfo.entityInfo.id)"
    cultureName: "en-US"
  ) {
    content
    permalink
  }
}
"@
$Object2 = Invoke-RestMethod -Uri 'https://www.thorlabs.com/graphql' -Method Post -Body (@{ query = $Query } | ConvertTo-Json -Compress) -ContentType 'application/json'
$Object3 = $Object2.data.page.content | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object3.tabs.Where({ $_.contentLink.expanded.name -eq 'Application' }, 'First')[0].contentLink.expanded.sections.Where({ $_.contentLink.expanded.name -eq 'Elliptec 32-Bit Software for 32-Bit Windows' }, 'First')[0].contentLink.expanded[0].download.url.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
}
$VersionX86 = $Object3.tabs.Where({ $_.contentLink.expanded.name -eq 'Application' }, 'First')[0].contentLink.expanded.sections.Where({ $_.contentLink.expanded.name -eq 'Elliptec 32-Bit Software for 32-Bit Windows' }, 'First')[0].contentLink.expanded[0].version

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object3.tabs.Where({ $_.contentLink.expanded.name -eq 'Application' }, 'First')[0].contentLink.expanded.sections.Where({ $_.contentLink.expanded.name -eq 'Elliptec 64-Bit Software for 64-Bit Windows' }, 'First')[0].contentLink.expanded[0].download.url.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
}
$VersionX64 = $Object3.tabs.Where({ $_.contentLink.expanded.name -eq 'Application' }, 'First')[0].contentLink.expanded.sections.Where({ $_.contentLink.expanded.name -eq 'Elliptec 64-Bit Software for 64-Bit Windows' }, 'First')[0].contentLink.expanded[0].version

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Installer = $TaskUpdate.CandidateState.Installer.Where({ $_.Architecture -eq 'x64' }, 'First')[0]
  $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
  Import-DumplingsPlugin 'Installer.InstallShield'
  $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile -Name 'Thorlabs ELLO.msi'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
