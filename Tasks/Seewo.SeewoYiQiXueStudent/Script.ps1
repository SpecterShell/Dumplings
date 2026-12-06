param($Context)

$Object1 = $Global:DumplingsStorage.SeewoApps['SeewoYiQiXueStudent']

# Version
$Context.CurrentState.Version = $Object1.softInfos.Where({ $_.useSystem -eq 1 }, 'First')[0].softVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.softInfos.Where({ $_.useSystem -eq 1 }, 'First')[0].downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
