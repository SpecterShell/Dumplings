param($Context)

$Prefix = 'https://desktop-release.notion-static.com/'

# x64
$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml
# arm64
$Object2 = Invoke-RestMethod -Uri "${Prefix}arm64-windows.yml" | ConvertFrom-Yaml

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object1.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object2.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = Join-Uri $Prefix "Notion-$($Context.CurrentState.Version).msix"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = Join-Uri $Prefix "Notion-arm64-$($Context.CurrentState.Version).msix"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
