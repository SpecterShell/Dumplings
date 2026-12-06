param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.luxafor.com/versioning/api/smartbutton_xk6swgg1qnfhf2l622b5jr28/latest'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://api.luxafor.com/versioning/download/smartbutton_xk6swgg1qnfhf2l622b5jr28/$($Context.CurrentState.Version)/LuxaforSmartButton-Installer-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
