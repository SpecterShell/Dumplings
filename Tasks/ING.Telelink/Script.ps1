param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://api.www.ing.be/be/public/pagemodel?pageUrl=/en/business/payments/telelink-isabel'
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [Newtonsoft.Json.Linq.JObject]::Parse($Object1.Content).SelectTokens('$..[?(@ =~ /Telelink.+\.zip$/)]').Where({ $true }, 'First')[0].ToString()
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ContentLength'
  LegacyState   = @{ ValidatorField = 'ContentLength' }
  AllowRollback = $true
  ReadVersion   = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'Telelink6.msi' | Out-Host
      Join-Path $InstallerFileExtracted 'Telelink6.msi' | Read-ProductVersionFromMsi
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
