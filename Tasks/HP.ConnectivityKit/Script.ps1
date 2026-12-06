param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.moravia-consulting.com/update.xml'

# x86
$Object2 = $Object1.update.site.os.Where({ $_.name -eq 'windows' }, 'First')[0].connkit
$VersionX86 = $Object2.f

# x64
$Object3 = $Object1.update.site.os.Where({ $_.name -eq 'windows64' }, 'First')[0].connkit
$VersionX64 = $Object3.f

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'burn'
  InstallerUrl  = $InstallerX86Url = 'https://' + $Object1.update.site.root.Replace('%1', $Object2.name.Replace('%1', $VersionX86))
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'burn'
  InstallerUrl  = $InstallerX64Url = 'https://' + $Object1.update.site.root.Replace('%1', $Object3.name.Replace('%1', $VersionX64))
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  InstallerUrl         = $InstallerX86Url -replace '\.exe$', '_msi.zip'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "$($InstallerX86Url | Split-Path -LeafBase).msi" }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  InstallerUrl         = $InstallerX64Url -replace '\.exe$', '_msi.zip'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "$($InstallerX64Url | Split-Path -LeafBase).msi" }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
