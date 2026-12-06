param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://firmverup.brother.co.jp/KNE_APP_UPDATE/app_update.asmx/fileUpdate' -Method Post -Body @'
<?xml version="1.0" encoding="utf-8"?>
<RequestInfo xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <AppDownloaderSetting>
    <AppId>IPSW</AppId>
    <InspectMode>0</InspectMode>
  </AppDownloaderSetting>
  <ModelInfo>
    <Name>IPSWV2</Name>
    <Spec>0804</Spec>
    <AppInfo>
      <Id>IPSW</Id>
      <Version>13.1.0.0</Version>
    </AppInfo>
  </ModelInfo>
  <NeedResponse>1</NeedResponse>
</RequestInfo>
'@

if ($Object1.ResponseInfo.UpdateInfo.VersionCheck -ne '0') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.ResponseInfo.UpdateInfo.LatestVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.ResponseInfo.UpdateInfo.Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
