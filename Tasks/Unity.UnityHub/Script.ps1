param($Context)

$Prefix = 'https://public-cdn.cloud.unity3d.com/hub/prod/'

$Feed = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Feed.Version

# RealVersion
# Since 3.21.0, Unity Hub encodes the release channel in the fourth field of the MSIX Identity/@Version, mapping GA to 65535 (earlier releases shipped X.Y.Z.0).
# WinGet requires PackageVersion to agree with the MSIX identity, so the manifest version is the four-part encoding while the ARP entries below keep the three-part product version.
if ($Feed.Version -match '^\d+\.\d+\.\d+$' -and [System.Version]$Feed.Version -ge [System.Version]'3.21.0') {
  $Context.CurrentState.RealVersion = "$($Feed.Version).65535"
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl = Join-Uri $Prefix $Feed.Files.Where({ $_.Url.Contains('x64') }, 'First')[0].Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl.Replace('x64', 'arm64')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = $InstallerUrl -replace '\.exe$', '.msix' -replace '-msix-converter'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = $InstallerUrl.Replace('x64', 'arm64') -replace '\.exe$', '.msix' -replace '-msix-converter'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Feed.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
