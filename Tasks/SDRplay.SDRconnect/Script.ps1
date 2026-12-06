param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.sdrplay.com/sdrconnect/' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = ($Object1.SelectSingleNode('//div[contains(@class, "media") and contains(./div[contains(@class, "media-body")], "SDRconnect Windows x64")]//a[contains(@class, "wpdm-download-link")]').Attributes['data-downloadurl'].Value | ConvertTo-HtmlDecodedText) -replace '[?&]refresh=[^&]+'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
