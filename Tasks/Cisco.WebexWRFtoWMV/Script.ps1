param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://help.webex.com/en-us/article/WBX000026388/WRF2WMV-Converter'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks
# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('atwrf2wmv') } catch {} }, 'First')[0].href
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
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'atwrf2wmv.msi' | Out-Host
      Import-DumplingsPlugin 'Installer.MSI'
      Join-Path $InstallerFileExtracted 'atwrf2wmv.msi' | Read-ProductVersionFromMsi
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
