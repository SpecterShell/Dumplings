param($Context)

$ExportSonicWallApps = Get-DumplingsTaskExport -From '#SonicWall' -Key 'SonicWallApps'

# x86
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $ExportSonicWallApps.Where({ $_ -match '/GVCSetup-Win32_[^/]+\.exe$' }, 'First')[0]
}

# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $ExportSonicWallApps.Where({ $_ -match '/GVCSetup-x64_[^/]+\.exe$' }, 'First')[0]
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
  ReadVersion    = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
