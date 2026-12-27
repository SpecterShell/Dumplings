param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://upgrade01.sky.shoretel.com/ClientInstall'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.InstallShield'; (Get-InstallShieldMsiInfo -Path $Path -Name 'Mitel Connect.msi').DisplayVersion }
  LegacyBaseline = @(
    @{
      Validator = 'ETag'
      Values    = @($Context.LastState['ETag'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
