param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://go.invantive.com/download/invantive-web-service' | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag'; InstallerIndex = 0 }
  ReadVersion   = {
    param($Path)
    $Path | Read-ProductVersionFromMsi
  }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
