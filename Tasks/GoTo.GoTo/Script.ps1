param($Context)

$Prefix = 'https://goto-desktop.goto.com/'
$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

$PrefixMachine = 'https://goto-desktop.goto.com/machine/'
$Object2 = Invoke-RestMethod -Uri "${PrefixMachine}latest.yml" | ConvertFrom-Yaml

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: User: $($Object1.version), Machine: $($Object2.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'nullsoft'
  Scope         = 'user'
  InstallerUrl  = Join-Uri $Prefix $Object1.files[0].url
}
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerType = 'nullsoft'
#   Scope         = 'machine'
#   InstallerUrl  = Join-Uri $PrefixMachine $Object2.files[0].url
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = "https://goto-desktop.goto.com/GoToSetupMachine-$($Context.CurrentState.Version)-ia32.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = "https://goto-desktop.goto.com/GoToSetupMachine-$($Context.CurrentState.Version)-x64.msi"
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
