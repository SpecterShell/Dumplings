param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://cdn.kobo.com/downloads/desktop/kobodesktop/kobosetup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.NSIS'; Read-ProductVersionFromNSIS -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
