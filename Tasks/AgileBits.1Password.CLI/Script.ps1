param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://app-updates.agilebits.com/check/1/0/CLI2/en/2.0.0/N'

# Version
$Context.CurrentState.Version = $Object1.available -eq '0' ? $Context.LastState.Version: $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://cache.agilebits.com/dist/1P/op2/pkg/v$($Context.CurrentState.Version)/op_windows_386_v$($Context.CurrentState.Version).zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://cache.agilebits.com/dist/1P/op2/pkg/v$($Context.CurrentState.Version)/op_windows_amd64_v$($Context.CurrentState.Version).zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
