param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://updates.sugarsync.com/versioninfo').client_version_info.product.Where({ $_.name -eq 'SugarSyncCaliente_Win32' })[0]

# Version
$Context.CurrentState.Version = "$($Object1.version.major).$($Object1.version.minor).$($Object1.version.revision)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.exec.path | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
