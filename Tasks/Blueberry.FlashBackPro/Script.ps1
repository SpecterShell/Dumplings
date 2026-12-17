param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://files.bbsoftware.co.uk/bbflbk5.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  RequestKey  = 'delivery-optimization-probe-v1'
  Probe       = {
    param($Uri)
    $Response = Get-WinGetDeliveryOptimizationResponseHeader -Uri $Uri
    if ($Response.StatusCode -eq 206) {
      $null = $Response.Headers.Remove('Content-Length')
      $Response.StatusCode = 200
    }
    return $Response
  }
  ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
