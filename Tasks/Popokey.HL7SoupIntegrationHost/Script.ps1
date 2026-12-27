param($Context)

$Prefix = 'https://www.integrationsoup.com/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href -match 'HL7 Soup Integration Host\.msi$' } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'Content-MD5'
  ReadVersion    = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
  LegacyBaseline = @(
    @{
      Validator  = 'Header'
      HeaderName = 'Content-MD5'
      Values     = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
