param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cloud.memsource.com/web/systemInfo/json'

# Version
$Context.CurrentState.Version = $Object1.translationEditor3PartVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.memsource.com/production/updates/memsource-editor/win/archive/install/Phrase-$($Context.CurrentState.Version)-windows.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
