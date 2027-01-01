param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://public.5t-cdn.com/tfile/tFile-win.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
