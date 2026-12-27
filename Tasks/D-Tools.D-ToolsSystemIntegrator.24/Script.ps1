param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.d-tools.com/si/v24/SIClient.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
  )
  ReadVersion           = { param($Path) Import-DumplingsPlugin 'Installer.AdvancedInstaller'; (Get-AdvancedInstallerMsiInfo -Path $Path -Name 'SIClient.msi').DisplayVersion }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
