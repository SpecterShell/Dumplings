$Response = Invoke-WebRequest -Uri 'https://www.axes4.com/en/download'
Publish-DumplingsTaskExport -Key 'Axes4DownloadPage' -Value ([ordered]@{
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