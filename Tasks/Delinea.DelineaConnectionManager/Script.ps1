param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.cm.thycotic.com/Delinea.ConnectionManager.WindowsInstaller.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'Content-MD5'
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
  LegacyBaseline = @(
    @{
      Validator  = 'Header'
      HeaderName = 'Content-MD5'
      Values     = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
