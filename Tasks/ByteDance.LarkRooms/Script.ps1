param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.larksuite.com/api/rooms/downloads' -Headers @{ cookie = '__tea__ug__uid=1' }

# Version
$Context.CurrentState.Version = $Object1.data.version.room.windows.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.version.room.windows.download_link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
