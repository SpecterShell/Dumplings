$Export_PythonVersions = Invoke-RestMethod -Uri 'https://www.python.org/ftp/python/index-windows.json'
Publish-DumplingsTaskExport -Key 'PythonVersions' -Value $Export_PythonVersions