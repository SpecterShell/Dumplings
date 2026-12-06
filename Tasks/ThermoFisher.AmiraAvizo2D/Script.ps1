param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.thermofisher.com/software-em-3d-vis/customerportal/download-center/avizo-2d-software-installers/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Amira-Avizo 2D (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
