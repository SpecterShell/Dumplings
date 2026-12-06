param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win'

# Version
$Context.CurrentState.Version = $Object1.result.downloadVO.outlookPlugin.version

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://zoom.us/client/$($Context.CurrentState.Version)/$($Object1.result.downloadVO.outlookPlugin.packageName)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
