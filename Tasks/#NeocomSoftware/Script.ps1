$Response = Invoke-WebRequest -Uri 'https://trbonet.com/downloads/'
Publish-DumplingsTaskExport -Key 'NeocomSoftwareDownloadPage' -Value ([ordered]@{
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