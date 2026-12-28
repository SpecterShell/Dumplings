param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = 'https://cdn.stardock.us/downloads/public/software/objectdock/v3/ObjectDock3_setup.exe'
}

# Version
$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = {
    param($Path)
    Import-DumplingsPlugin 'Installer.SetupFactory'
    (Get-SetupFactoryInfo -Path $Path).DisplayVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
