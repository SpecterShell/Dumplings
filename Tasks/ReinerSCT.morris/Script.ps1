param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dp.reiner-sct.com/morris/versions.dat'

# Version
$Context.CurrentState.Version = $Object1.application.morris.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://dp.reiner-sct.com/downloads/d.php?s=mo&f=morris_V_$($Context.CurrentState.Version.Replace('.', '_')).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
