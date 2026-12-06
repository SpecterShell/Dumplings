param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.memtime.com/release/v2/app/latest-installers?updateChannel=stable&stage=production'
# x64
$Object2 = $Object1.installers.windows.Where({ $_.arch -eq 'x64' -and $_.installer_type -eq 'nsis' }, 'First')[0]
$VersionX64 = $Object2.version -replace '(?<=^|\.)0+(?=\d)'
# arm64
$Object3 = $Object1.installers.windows.Where({ $_.arch -eq 'arm64' -and $_.installer_type -eq 'nsis' }, 'First')[0]
$VersionARM64 = $Object3.version -replace '(?<=^|\.)0+(?=\d)'

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionARM64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://releases.memtime.com/$($Object2.location)/$($Object2.installer)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://releases.memtime.com/$($Object3.location)/$($Object3.installer)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.released_at | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
