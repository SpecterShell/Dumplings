param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://app.kabeen.io/download/packages/server/latest/kabeen-server-agent-x86_64.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'x-goog-hash'
  SelectValue    = { param($Values) @($Values) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_.StartsWith('md5=') } | ForEach-Object { $_.Substring(4) } }
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
  LegacyBaseline = @(
    @{
      Architecture = 'x64'
      Validator    = 'Header'
      HeaderName   = 'x-goog-hash'
      Values       = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
