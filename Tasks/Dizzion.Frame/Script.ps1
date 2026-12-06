param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://prod-sup-5683567dcbd60804cb34.s3.amazonaws.com/Frame+App/latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += $Installer = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://prod-sup-5683567dcbd60804cb34.s3.amazonaws.com/Frame+App/$($Context.CurrentState.Version)/win32/x64/Frame.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
