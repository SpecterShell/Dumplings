param($Context)

$Object1 = Invoke-RestMethod -Uri 'http://mtupdates.altervista.org/download/MT.currver' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Info.AppCurrentVersionText

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'inno'
  InstallerUrl        = 'https://www.havysoft.cl/download/MT-Install.zip'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
