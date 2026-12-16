param($Context)

$ExportAnyLogicApps = Get-DumplingsTaskExport -From '#AnyLogic' -Key 'AnyLogicApps' | ConvertFrom-Xml

$Object1 = $ExportAnyLogicApps.BuildDescriptor.Build.Where({ $_.OS -eq 'win64' -and $_.Edition -eq 'Professional' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.Version

# RealVersion
$Context.CurrentState.Version = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
