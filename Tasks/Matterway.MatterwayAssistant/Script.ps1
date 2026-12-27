param($Context)

# Installer — the official download URL is versionless, so the version and change evidence come from the MSI bytes
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://download.matterway.io/assistant/windows/msiPerMachine/latest/matterway-assistant.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
