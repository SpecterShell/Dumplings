param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win'

# Version
$Context.CurrentState.Version = $Object1.result.downloadVO.zoomRoomsX64.displayVersion -replace '^(\d+(?:\.\d+)+) \((\d+)\)', '$1.$2'

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = "https://cdn.zoom.us/prod/$($Context.CurrentState.Version)/x64/zoomrooms-$($Context.CurrentState.Version)-x64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = "https://cdn.zoom.us/prod/$($Context.CurrentState.Version)/x64/zoomrooms-$($Context.CurrentState.Version)-x64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
