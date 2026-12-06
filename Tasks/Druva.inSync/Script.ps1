param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://downloads.druva.com/insync/js/data.json').Where({ $_.title -eq 'Windows' }, 'First')[0].installerDetails[0]

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
