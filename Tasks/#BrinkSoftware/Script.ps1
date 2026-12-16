$Response = Invoke-WebRequest -Uri 'https://www.ibis.nl/downloads-0'
Publish-DumplingsTaskExport -Key 'BrinkSoftwareDownloadPage' -Value ([ordered]@{
  Links = @(
    foreach ($Link in @($Response.Links)) {
      [ordered]@{
        href      = [string]$Link.href
        innerText = [string]$Link.innerText
        outerHTML = [string]$Link.outerHTML
      }
    }
  )
})