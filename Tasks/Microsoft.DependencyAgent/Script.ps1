param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://aka.ms/dependencyagentwindows'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'Content-MD5'
  ReadVersion    = {
    param($Path)
    $Version = Read-ProductVersionFromExe -Path $Path
    if ([string]::IsNullOrWhiteSpace($Version)) { return $null }
    @{
      Version     = $Version
      RealVersion = $Version.Split('.')[0..2] -join '.'
    }
  }
  LegacyBaseline = @(
    @{
      Validator  = 'Header'
      HeaderName = 'Content-MD5'
      Values     = @($Context.LastState['Hash'])
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
