param($Context)

$Object1 = $Global:DumplingsStorage.MYOBApps.items.Where({ $_.fields.product -eq 'AccountRight MSI' -and -not $_.fields.version.Contains('AddOn Connector') }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.fields.version, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.fields.installerLink
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
