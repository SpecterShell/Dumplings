param($Context)

$Prefix = 'https://cliqconnect.assaabloy.com/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}updates.xml"
# windows-x64
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.fileName.StartsWith('CLIQ_Connect_windows-x64') }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object2.fileName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
