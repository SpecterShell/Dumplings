param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.invantive.eu/current/Invantive Bridge for Developers.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  ReadVersion   = {
    param($Path)
    Import-DumplingsPlugin 'Installer.MSI'
    $Path | Read-ProductVersionFromMsi
  }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
