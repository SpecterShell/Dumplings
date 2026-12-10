param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://madronalabs.com/products/aalto'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href -match '/installers/aalto/Aalto\d+(?:\.\d+)+\.exe$' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '/Aalto(?<Version>\d+(?:\.\d+)+)\.exe$').Groups['Version'].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
