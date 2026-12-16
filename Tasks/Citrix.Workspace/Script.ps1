param($Context)

$Prefix = 'https://downloadplugins.citrix.com/ReceiverUpdates/Prod'
# $Object1 = (Invoke-RestMethod -Uri "${Prefix}/catalog_win3.xml").Catalog.CatalogVersion.Installers.Where({ $_.name -eq '1CDF566D-B2C7-47CA-802F-6283C862E1D6' -or $_.name -eq 'WorkspaceApp' }, 'First')[0].Installer.Where({ $_.Stream -eq 'Current' }) | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1
$Object2 = (Invoke-RestMethod -Uri "${Prefix}/catalog_win3_x64.xml").Catalog.CatalogVersion.Installers.Where({ $_.name -eq '1CDF566D-B2C7-47CA-802F-6283C862E1D6' -or $_.name -eq 'WorkspaceAppX64' }, 'First')[0].Installer.Where({ $_.Stream -eq 'Current' }) | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1
$Object3 = (Invoke-RestMethod -Uri "${Prefix}/catalog_win3_arm64.xml").Catalog.CatalogVersion.Installers.Where({ $_.name -eq '1CDF566D-B2C7-47CA-802F-6283C862E1D6' -or $_.name -eq 'WorkspaceAppARM64' }, 'First')[0].Installer.Where({ $_.Stream -eq 'Current' }) | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# if ($Object1.Version -ne $Object2.Version) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.Version), x64: $($Object2.Version)"
#   return
# }
if ($Object3.Version -ne $Object2.Version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object2.Version), arm64: $($Object3.Version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = "${Prefix}$($Object1.DownloadURL)"
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}$($Object2.DownloadURL)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "${Prefix}$($Object3.DownloadURL)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.StartDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
