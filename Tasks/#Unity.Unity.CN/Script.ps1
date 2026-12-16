$Export_UnityCNApps = Invoke-RestMethod -Uri 'https://public-cdn.cloud.unitychina.cn/hub/prod/releases-win32.json'
Publish-DumplingsTaskExport -Key 'UnityCNApps' -Value $Export_UnityCNApps