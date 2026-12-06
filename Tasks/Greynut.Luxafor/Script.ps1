param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.luxafor.com/versioning/api/luxafor_blz159is6sp00pugtpqi0fvq/latest'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://api.luxafor.com/versioning/download/luxafor_blz159is6sp00pugtpqi0fvq/$($Context.CurrentState.Version)/LuxaforApp-Installer-$($Context.CurrentState.Version)-nonet.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
