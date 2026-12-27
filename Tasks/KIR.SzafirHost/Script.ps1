param($Context)

$ExportKIRDownloadPage = Get-DumplingsTaskExport -From '#KIR' -Key 'KIRDownloadPage' | ConvertFrom-Html

$Object1 = $ExportKIRDownloadPage.SelectSingleNode('//div[@class="drivers__text" and contains(., "SzafirHost") and contains(., "32-bit")]')
$Object2 = $ExportKIRDownloadPage.SelectSingleNode('//div[@class="drivers__text" and contains(., "SzafirHost") and contains(., "64-bit")]')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Get-RedirectedUrl -Uri $Object1.SelectSingleNode('./following-sibling::a[contains(@class, "drivers__link")]').Attributes['href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl -Uri $Object2.SelectSingleNode('./following-sibling::a[contains(@class, "drivers__link")]').Attributes['href'].Value
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Header'
  HeaderName  = 'x-goog-hash'
  SelectValue = { param($Values) @($Values) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_.StartsWith('md5=') } | ForEach-Object { $_.Substring(4) } }
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
