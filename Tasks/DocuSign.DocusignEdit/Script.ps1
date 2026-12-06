param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://pub.springcm.com/published/201305/VersionInfo/docusign%20editv2%20windows'

# Version
$Context.CurrentState.Version = $Object1.VersionInfo.VersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.VersionInfo.DownloadLocation | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
