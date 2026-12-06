param($Context)

$Object1 = Invoke-RestMethod -Uri "https://www.datensen.com/api/MeteorModeler/v3/$($Context.Status.Contains('New') ? '9.1.0' : $Context.LastState.Version)/t/trial/d/0"

# Version
$Context.CurrentState.Version = $Object1.data[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.datensen.com/downloads/Meteor Modeler-$($Context.CurrentState.Version)-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
