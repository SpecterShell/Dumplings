param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://pathloss.com/antradver.txt'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://pathloss.com/antrad_setup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.InstallShield'; (Get-InstallShieldMsiInfo -Path $Path -Name 'AntRad.msi').DisplayVersion }
  LegacyBaseline = @(
    @{
      Validator = 'ETag'
      Values    = @($Context.LastState['ETag'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
