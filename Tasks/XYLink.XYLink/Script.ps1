param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cloud.xylink.com/api/rest/en/version?platform=desktop_pc'

# Version
$Context.CurrentState.Version = $Object1.versionName

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.appUrl | Split-Uri -LeftPart 'Path'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
