param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://store2.myviewboard.com/uploads/AirSyncSender/updates.txt' | Read-ResponseContent -Encoding 'windows-1252' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Update.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Update.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
