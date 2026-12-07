param($Context)

$Context.CurrentState = $Global:DumplingsStorage.WondershareUpgradeInfo['5371']

if ($Context.CurrentState.Installer[0].InstallerUrl.Contains('_gray')) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "The version $($Context.CurrentState.Version) is an A/B test version"
  return
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
