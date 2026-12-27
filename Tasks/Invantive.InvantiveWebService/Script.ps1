param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://go.invantive.com/download/invantive-web-service' | ConvertTo-UnescapedUri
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
