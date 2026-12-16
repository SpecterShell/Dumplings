$Export_NxWitnessApps = Invoke-RestMethod -Uri 'https://nxvms.com/api/utils/downloads-releases'
Publish-DumplingsTaskExport -Key 'NxWitnessApps' -Value $Export_NxWitnessApps