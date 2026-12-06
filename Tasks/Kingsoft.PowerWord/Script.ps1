param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://report2.iciba.com/report/pc/versionUpdate' -Body @{
  version = $Context.Status.Contains('New') ? '2022.1.1.0141' : $Context.LastState.Version
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = 'https://download.iciba.com/pc/personal2016/PowerWord.800.12012.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
