param($Context)

$ExportDYMOApps = Get-DumplingsTaskExport -From '#DYMO' -Key 'DYMOApps'

$Objects = $ExportDYMOApps.records.Where({ $_.software -eq 'DYMO Connect for Desktop' })
$LatestVersion = $Objects | Sort-Object -Property { [ChunkVersion]$_.version } -Bottom 1 | Select-Object -ExpandProperty 'version'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Objects.Where({ $_.osVersion -eq 'Windows 11' -and $_.version -eq $LatestVersion -and $_.architecture -eq '64' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Objects.Where({ $_.osVersion -eq 'Windows 11' -and $_.version -eq $LatestVersion -and $_.architecture -eq 'ARM' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
