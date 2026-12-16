$Export_SmartBearApps = Invoke-RestMethod -Uri 'https://services.smartbear.team/api/replacer/'
Publish-DumplingsTaskExport -Key 'SmartBearApps' -Value $Export_SmartBearApps