param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = 'https://cdn.stardock.us/downloads/public/software/cursorfx/CursorFX4-sd-setup.exe'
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
