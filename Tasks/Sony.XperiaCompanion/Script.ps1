param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://app.swup.update.sony.net/xperia-companion/update-application/windows/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.updateApplication.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://app.swup.update.sony.net/xperia-companion/installers/latest/Xperia_Companion.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
