param($Context)

$DownloadPage = Invoke-WebRequest -Uri 'https://twinpet.ai/download/' | ConvertFrom-Html
$JsonLdNode = $DownloadPage.SelectSingleNode('//script[@type="application/ld+json"]')
$SoftwareApp = ($JsonLdNode.InnerText | ConvertFrom-Json).'@graph' | Where-Object { $_.'@type' -eq 'SoftwareApplication' } | Select-Object -First 1

# Version
$Context.CurrentState.Version = $SoftwareApp.softwareVersion

# Installer
$X64Url = @($SoftwareApp.downloadUrl | Where-Object { $_ -match '-x64\.exe$' })[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
