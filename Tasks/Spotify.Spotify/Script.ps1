param($Context)

# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://download.scdn.co/SpotifyFullSetupX64.exe'
}

# arm64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://download.scdn.co/SpotifyFullSetupARM64.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  LegacyBaseline = @(
    @{
      Architecture = 'x64'
      Validator    = 'ETag'
      Values       = @($Context.LastState['ETag'])
    }
    @{
      Architecture = 'arm64'
      Validator    = 'ETag'
      Values       = @($Context.LastState['ETagARM64'])
    }
  )
  ReadVersion    = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
