$Response = Invoke-WebRequest -Uri 'https://www.amazondcv.com/'
Publish-DumplingsTaskExport -Key 'NICESoftwareDownloadPage' -Value ([ordered]@{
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