param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://rdc.adobe.io/adm/actionList?installerName=readerdc_mui_a_install.exe&defaultInstallerName=readerdc_mui&os=windows' -Headers @{ 'X-API-Key' = 'dc-rdc-adm-client' }
$Object2 = $Object1.productList.Where({ $_.title -eq 'Adobe Acrobat Reader' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
