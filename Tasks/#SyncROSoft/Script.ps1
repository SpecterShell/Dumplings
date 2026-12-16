$BuildFileUri = (Invoke-RestMethod -Uri 'https://www.oxygenxml.com/allVersions.xml').versions.version | Sort-Object -Property { [int]$_.number } -Bottom 1 | Select-Object -ExpandProperty 'build-file'
$SyncROSoftXml = Invoke-RestMethod -Uri $BuildFileUri
Publish-DumplingsTaskExport -Key 'SyncROSoftApps' -Value ([string]$SyncROSoftXml.OuterXml)