param($Context)

$ExportDYMOApps = Get-DumplingsTaskExport -From '#DYMO' -Key 'DYMOApps'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportDYMOApps.records.Where({ $_.software -eq 'DYMO Scale Software' -and $_.osVersion -eq 'Windows 11' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
