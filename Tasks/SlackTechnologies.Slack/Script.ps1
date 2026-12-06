param($Context)

# x64 EXE
$Object1 = Invoke-RestMethod -Uri 'https://slack.com/api/desktop.latestRelease?arch=x64&variant=exe'
# x64 MSI
# $Object2 = Invoke-RestMethod -Uri 'https://slack.com/api/desktop.latestRelease?arch=x64&variant=msi'
# x64 MSIX
$Object3 = Invoke-RestMethod -Uri 'https://slack.com/api/desktop.latestRelease?arch=x64&variant=msix'
# arm64 MSIX
$Object4 = Invoke-RestMethod -Uri 'https://slack.com/api/desktop.latestRelease?arch=arm64&variant=msix'

# if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.version } -Unique).Count -gt 1) {
if (@(@($Object1, $Object3, $Object4) | Sort-Object -Property { $_.version } -Unique).Count -gt 1) {
  # Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 EXE: $($Object1.version), x64 MSI: $($Object2.version), x64 MSIX: $($Object3.version), arm64 MSIX: $($Object4.version)"
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 EXE: $($Object1.version), x64 MSIX: $($Object3.version), arm64 MSIX: $($Object4.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Object1.download_url
}
# $Context.CurrentState.Installer += $Installer = [ordered]@{
#   Architecture  = 'x64'
#   InstallerType = 'wix'
#   InstallerUrl  = $Object2.download_url
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = $Object3.version -eq $Object1.version ? $Object3.download_url : "https://downloads.slack-edge.com/desktop-releases/windows/x64/$($Context.CurrentState.Version)/Slack.msix"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = $Object4.version -eq $Object1.version ? $Object4.download_url : "https://downloads.slack-edge.com/desktop-releases/windows/arm64/$($Context.CurrentState.Version)/Slack.msix"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$Candidate = $TaskUpdate.CandidateState
if ($TaskUpdate.NeedsMetadata) {
  $null = Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Candidate.Version
    SourceVersion     = $Candidate.Version
    PackageLocale     = $Context.Config.Ice.Locale
  } -Lookup @{}
  if ('ReleaseNotesUrl' -in $Context.IceSnapshot.MissingFields) {
    $Candidate.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate
