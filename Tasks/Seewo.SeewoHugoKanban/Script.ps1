param($Context)

$ExportSeewoApps = Get-DumplingsTaskExport -From '#Seewo' -Key 'SeewoApps'

$Object1 = $ExportSeewoApps['SeewoHugoKanbanWebApp']

# Version
$Context.CurrentState.Version = $Object1.softInfos[0].softVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.softInfos[0].downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
