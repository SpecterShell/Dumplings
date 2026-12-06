param($Context)

$Prefix = 'https://download.dataservices.theice.com/products/iceexcel/install/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}info"

# Version
$Context.CurrentState.Version = $Object1.VERSION

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.INSTALLER
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
