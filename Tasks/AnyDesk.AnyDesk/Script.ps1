param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.anydesk.com/AnyDesk.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  LegacyState = @{ ValidatorField = 'LastModified' }
  ReadVersion = { param($Path) Read-FileVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
