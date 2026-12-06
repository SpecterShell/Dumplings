param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://id.eesti.ee/config.json'

# Version
$Context.CurrentState.Version = $Object1.'WIN-LATEST'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.'WIN-DOWNLOAD'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
