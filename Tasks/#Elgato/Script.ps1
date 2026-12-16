$Object1 = Invoke-RestMethod -Uri 'https://live.elgato.webscale.site/graphql?query=query%20contentJson(%24identifier%3A%5BString%5D%24contentType%3AString%24options%3AContentJsonOptionsInput)%7BcontentJson(identifiers%3A%24identifier%20contentType%3A%24contentType%20options%3A%24options)%7Bidentifier%20entries%7D%7D&operationName=contentJson&variables=%7B%22contentType%22%3A%22downloads%22%2C%22identifier%22%3A%5B%22downloads%22%5D%2C%22options%22%3A%7B%22level%22%3A1%7D%7D&locale=en-US' -Headers @{
  'x-pylot-query'   = 'contentJson'
  'x-pylot-backend' = 'elgato'
}
$Export_ElgatoApps = $Object1.data.contentJson[0].entries | ConvertFrom-Json
Publish-DumplingsTaskExport -Key 'ElgatoApps' -Value $Export_ElgatoApps