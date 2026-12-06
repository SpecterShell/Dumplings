param($Context)

$Prefix = 'https://installer.bea-brak.de/cs/installation/1/'
$Object1 = Invoke-RestMethod -Uri "${Prefix}updates.xml"
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '2224' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl    = Join-Uri $Prefix $Object2.fileName
  InstallerSha256 = $Object2.sha256Sum.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
