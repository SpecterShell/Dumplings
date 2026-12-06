param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://speech-desktop-app-update.speech.com/sl-desktop-app-updates/latest/speechlive-desktop-windows-win64.msi'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($Path) Read-ProductVersionFromMsi -Path $Path }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
