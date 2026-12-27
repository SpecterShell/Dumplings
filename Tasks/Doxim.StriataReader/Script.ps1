param($Context)

# x86
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://reader.striata.com/downloads/Windows/32bit/striata-reader.msi'
}

# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://reader.striata.com/downloads/Windows/64bit/striata-reader.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  LegacyBaseline = @(
    @{
      Architecture = 'x86'
      Validator    = 'ETag'
      Values       = @($Context.LastState['ETag'])
    }
    @{
      Architecture = 'x64'
      Validator    = 'ETag'
      Values       = @($Context.LastState['ETagX64'])
    }
  )
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
