param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.c3excel.com/datalink/Version.html'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, '\[version\](\d+(?:\.\d+)+)\[/version\]').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.c3excel.com/datalink/Downloads/curveseries$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
