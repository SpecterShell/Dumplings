param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://cdn-ffc.oobesaas.adobe.com/core/v1/applications?name=CreativeCloud&platform=win64').applications.application.Where({ $_.name -eq 'CreativeCloud' }, 'First')[0]
$Version = [string]$Object1.version

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://prod-rel-ffc-ccm.oobesaas.adobe.com/adobe-ffc-external/core/v1/wam/download?sapCode=KCCC&wamFeature=nuj-live'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'Hash'
  LegacyState   = @{ InstallerIndex = 0 }
  AllowRollback = $true
  VersionKey    = $Version
  ReadVersion   = { $Version }.GetNewClosure()
  RequestKey    = 'creative-cloud-date-query-v1'
  Download      = {
    param($Uri, $DestinationPath)
    Invoke-WebRequest -Uri "${Uri}&t=$(Get-Date -Format 'yyyyMMdd')" -Method Get -OutFile $DestinationPath -ErrorAction Stop
    @{ Path = $DestinationPath }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
