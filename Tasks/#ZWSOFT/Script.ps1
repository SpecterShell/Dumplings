$Export_ZWSOFTApps = Invoke-RestMethod -Uri 'https://www.zwsoft.cn/index.php?g=Api&m=Common&a=getDownloadCenterProduct' -Method Post -Body @{
  environment = 'pc'
  system      = 'Windows'
  page        = '1'
}

$Object1 = Invoke-RestMethod -Uri 'https://www.zwsoft.cn/index.php?g=Api&m=Common&a=getDownloadCenterProduct' -Method Post -Body @{
  environment = 'pc'
  system      = 'Windows'
  page        = '2'
}

$Export_ZWSOFTApps.data += $Object1.data

Publish-DumplingsTaskExport -Key 'ZWSOFTApps' -Value $Export_ZWSOFTApps