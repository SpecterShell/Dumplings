param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://cdn.caramba-switcher.com/files/win/CarambaSwitcherProSetup-latest.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = { param($Path) Read-FileVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
