param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = 'https://ei5di.com/sd/sdsetup.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = {
    param($Path)
    Import-DumplingsPlugin 'Installer.Inno'
    ((Get-InnoInfo -Path $Path).AppVerName -replace '^SD\s+V', '').Trim()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
