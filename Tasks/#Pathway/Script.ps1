$Response = Invoke-WebRequest -Uri 'https://www.hovercam.com/support/downloads'
Publish-DumplingsTaskExport -Key 'PathwayDownloadPage' -Value ([ordered]@{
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