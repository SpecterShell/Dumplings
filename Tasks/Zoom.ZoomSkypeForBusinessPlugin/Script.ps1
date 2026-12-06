param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win'

# Version
$Context.CurrentState.Version = $Object1.result.downloadVO.lyncPlugin.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://zoom.us/client/$($Context.CurrentState.Version)/$($Object1.result.downloadVO.lyncPlugin.packageName)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
