param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://downloads.nordlayer.com/win/latest/update.xml' | Read-ResponseContent | ConvertFrom-Xml).channels.channel.Where({ $_.name -notin @('staging', 'updates', 'test') }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.releases.release.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.releases.release.update.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  Import-DumplingsPlugin 'Installer.AdvancedInstaller'
  $InstallerInfo = Get-AdvancedInstallerMsiInfo -Path $InstallerFile -Name 'NordLayerSetup.msi'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
