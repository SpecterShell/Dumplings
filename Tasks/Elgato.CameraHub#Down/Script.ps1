param($Context)

$Object1 = $Global:DumplingsStorage.ElgatoApps.downloadData.'camera-hub-win'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadURL
}

# Version
$Context.CurrentState.Version = [regex]::Matches($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)')[-1].Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
