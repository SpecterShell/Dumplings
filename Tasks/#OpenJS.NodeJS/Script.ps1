$Export_NodeJSReleases = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json'
Publish-DumplingsTaskExport -Key 'NodeJSReleases' -Value $Export_NodeJSReleases