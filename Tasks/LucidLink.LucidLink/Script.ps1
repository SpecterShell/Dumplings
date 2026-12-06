param($Context)

$Prefix = 'https://releases.lucidlink.com/prod/win/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}installer.json"

# Version
$Context.CurrentState.Version = "$($Object1.version.major).$($Object1.version.minor).$($Object1.version.build)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.installerFile
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
