param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ideservice.alipay.com/ide/api/pluginVersion.json?platform=win&clientType=assistant' -Headers @{ Referer = 'https://openhome.alipay.com' }

# Version
$Context.CurrentState.Version = $Object1.baseResponse.data.versionName

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.baseResponse.data.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
