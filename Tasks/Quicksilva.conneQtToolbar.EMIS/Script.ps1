param($Context)

$Object1 = Invoke-RestMethod -Uri "https://software.quicksilva.info/live-emis-toolbar/update?version=$($Context.Status.Contains('New') ? '1.5.0.861' : $Context.LastState.Version)"

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.location
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
