param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.iv-cdn.com/bundles/bundles.json'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.client.platforms.win64.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.NSIS'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromNSIS
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
