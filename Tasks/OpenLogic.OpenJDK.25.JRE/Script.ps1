param($Context)

$ExportOpenLogicBuilds = Get-DumplingsTaskExport -From '#OpenLogic' -Key 'OpenLogicBuilds'

$Object1 = $ExportOpenLogicBuilds.Where({ $_.Package -eq 'openlogic-openjdk-jre' -and $_.Version.StartsWith('25.') }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.Version -replace '\+', '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = $Object1.Arch
  InstallerUrl = $Object1.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
