param($Context)

$ExportOpenLogicBuilds = Get-DumplingsTaskExport -From '#OpenLogic' -Key 'OpenLogicBuilds'

$Object1 = $ExportOpenLogicBuilds.Where({ $_.Package -eq 'openlogic-openjdk-jre' -and $_.Version.StartsWith('8u') })

# Version
$Context.CurrentState.Version = $Object1[0].Version -replace '^8u', '8.0.' -replace '-b', '.'

# Installer
foreach ($Object2 in $Object1.Where({ $_.Version -eq $Object1[0].Version })) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = $Object2.Arch
    InstallerUrl = $Object2.Url
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
