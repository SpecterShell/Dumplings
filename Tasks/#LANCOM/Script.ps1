$Response = Invoke-WebRequest -Uri 'https://rs-nc.rohde-schwarz.com/en/downloads'
Publish-DumplingsTaskExport -Key 'LANCOMDownloadPage' -Value ([ordered]@{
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