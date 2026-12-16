$Response = Invoke-WebRequest -Uri 'https://www.dfnetresearch.com/dfdiscover-cdms/downloads/'
Publish-DumplingsTaskExport -Key 'DFNetResearchDownloadPage' -Value ([ordered]@{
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