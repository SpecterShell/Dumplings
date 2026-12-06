param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://teams.ringcentral.com/assets/desktop-plugin/rc/prod-v2/windows/build.yml' | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri 'https://teams.ringcentral.com/assets/desktop-plugin/rc/packages/windows/' $Object1.files.Where({ $_.url.Contains('ia32') }, 'First')[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri 'https://teams.ringcentral.com/assets/desktop-plugin/rc/packages/windows/' $Object1.files.Where({ $_.url.Contains('x64') }, 'First')[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri 'https://teams.ringcentral.com/assets/desktop-plugin/rc/packages/windows/' ($Object1.files.Where({ $_.url.Contains('ia32') }, 'First')[0].url -replace '(?<=RingCentralForTeamsDesktopPlugin-)', 'admin-' -replace '\.exe$', '.msi')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri 'https://teams.ringcentral.com/assets/desktop-plugin/rc/packages/windows/' ($Object1.files.Where({ $_.url.Contains('x64') }, 'First')[0].url -replace '(?<=RingCentralForTeamsDesktopPlugin-)', 'admin-' -replace '\.exe$', '.msi')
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
