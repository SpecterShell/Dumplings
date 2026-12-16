param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://clyr-privacy.vercel.app/ClyrSetup.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Version = Read-ProductVersionFromExe -Path $Path
    if ([string]::IsNullOrWhiteSpace($Version)) {
      throw 'The installer did not provide a ProductVersion.'
    }
    $Version.Trim()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
