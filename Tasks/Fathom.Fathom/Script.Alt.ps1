param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://electron-update.fathom.video/download/exe'
}

# Version
$Context.CurrentState.Version = [regex]::Match((Get-RedirectedUrl1st -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method GET), '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
