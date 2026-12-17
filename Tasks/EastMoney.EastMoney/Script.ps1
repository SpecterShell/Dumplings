param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://emdesk.eastmoney.com/pc_activity/Pages/VIPTrade/pages/' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https:' + $Object1.SelectSingleNode('//a[@id="down-a"]').Attributes['href'].Value
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'Content-MD5'
  ReadVersion    = {
    param($Path)
    $Extracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"$Extracted" $Path 'config/app_cfg.xml' | Out-Host
      $Object2 = Get-Content -LiteralPath (Join-Path $Extracted 'app_cfg.xml') -Raw | ConvertFrom-Xml
      [regex]::Match($Object2.root.app.name, '(\d+\.\d+\.\d+)').Groups[1].Value
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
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
