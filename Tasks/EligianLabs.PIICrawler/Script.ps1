param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://downloads.eligian.com/piicrawler-versions.json'

# Version
$Context.CurrentState.Version = $Object1.win_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.eligian.com/PIICrawler-signed.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
