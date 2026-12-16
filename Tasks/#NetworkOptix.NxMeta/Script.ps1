$Export_NxMetaApps = Invoke-RestMethod -Uri 'https://nxvms.com/api/utils/downloads-releases'
Publish-DumplingsTaskExport -Key 'NxMetaApps' -Value $Export_NxMetaApps