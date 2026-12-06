param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://download.winamp.com/winamp/winamp_latest_full.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = { param($Path) Read-ProductVersionFromNSIS -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
