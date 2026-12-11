param($Context)

$Prefix = 'https://openrainbow.com/downloads/'
# x86 user
$Object1 = Invoke-RestMethod -Uri "${Prefix}latest_desktop.yml" | ConvertFrom-Yaml
# x86 machine
$Object2 = Invoke-RestMethod -Uri "${Prefix}latest_desktop_machine.yml" | ConvertFrom-Yaml
# x64 user
$Object3 = Invoke-RestMethod -Uri "${Prefix}latest_desktop-x64.yml" | ConvertFrom-Yaml
# x64 machine
$Object4 = Invoke-RestMethod -Uri "${Prefix}latest_desktop_machine-x64.yml" | ConvertFrom-Yaml

if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86 user: $($Object1.version), x86 machine: $($Object2.version), x64 user: $($Object3.version), x64 machine: $($Object4.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
# The offline MSI requires the Visual C++ 2015 Runtime of matching architecture, otherwise it aborts with a setup dialog.
# The validation pipeline installs dependencies for only one installer entry per run, so both runtimes are declared on every entry.
$Dependencies = [ordered]@{
  PackageDependencies = @(
    [ordered]@{ PackageIdentifier = 'Microsoft.VCRedist.2015+.x86' }
    [ordered]@{ PackageIdentifier = 'Microsoft.VCRedist.2015+.x64' }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  Scope         = 'user'
  InstallerUrl  = $Prefix + $Object1.files[0].url
  Dependencies  = $Dependencies
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = $Prefix + $Object2.files[0].url
  Dependencies  = $Dependencies
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'msi'
  Scope         = 'machine'
  InstallerUrl  = $Prefix + $Object2.files[0].url.Replace('_Electron', '_Offline').Replace('.exe', '.msi')
  Dependencies  = $Dependencies
}
$Context.CurrentState.Installer += $Installer = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'user'
  InstallerUrl  = $Prefix + $Object3.files[0].url
  Dependencies  = $Dependencies
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = $Prefix + $Object4.files[0].url
  Dependencies  = $Dependencies
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  Scope         = 'machine'
  InstallerUrl  = $Prefix + $Object4.files[0].url.Replace('_Electron', '_Offline').Replace('.exe', '.msi')
  Dependencies  = $Dependencies
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object3.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
