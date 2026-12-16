$AnyLogicXml = Invoke-RestMethod -Uri 'https://www.anylogic.com/files/AnyLogicUpdate.xml'
Publish-DumplingsTaskExport -Key 'AnyLogicApps' -Value ([string]$AnyLogicXml.OuterXml)