param($Context)

$Manifest = Invoke-RestMethod -Uri 'https://www.libtv.com/actions/desktop-release-manifest'
$X64Target = $Manifest.targets.Where({ $_.platform -eq 'windows' -and $_.architecture -eq 'x64' }, 'First')[0]

# Version
$Context.CurrentState.Version = $X64Target.release.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Target.release.download.url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $X64Target.release.publishedAt | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
