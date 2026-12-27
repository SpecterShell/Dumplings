param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://1ic.nl/BPMN_RPA/BPMN-RPA Studio.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
