param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win'

$VersionMatches = [regex]::Match($Object1.result.downloadVO.zoomRC.displayVersion, '((\d+\.\d+)\.\d+) \((\d+)\)')

# Version
$Context.CurrentState.Version = "$($VersionMatches.Groups[1].Value).$($VersionMatches.Groups[3].Value)"

# RealVersion
$Context.CurrentState.RealVersion = "$($VersionMatches.Groups[2].Value).$($VersionMatches.Groups[3].Value)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://zoom.us/client/$($Context.CurrentState.Version)/$($Object1.result.downloadVO.zoomRC.packageName)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
