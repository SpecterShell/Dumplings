param($Context)

$ExportDYMOApps = Get-DumplingsTaskExport -From '#DYMO' -Key 'DYMOApps'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportDYMOApps.records.Where({ $_.software -eq 'DYMO PrinterServer Control Center' -and $_.osVersion -eq 'Windows 8.1' }, 'Last')[0].url | ConvertTo-UnescapedUri | ConvertTo-Https
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.InstallShield'; (Get-InstallShieldMsiInfo -Path $Path -Name 'LabelWriter Print Server Control Center.msi').DisplayVersion }
  LegacyBaseline = @(
    @{
      Validator = 'ETag'
      Values    = @($Context.LastState['ETag'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
