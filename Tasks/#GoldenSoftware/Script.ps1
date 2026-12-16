$Response = Invoke-WebRequest -Uri 'https://www.goldensoftware.com/support/download-install/'
Publish-DumplingsTaskExport -Key 'GoldenSoftwareDownloadPage' -Value ([ordered]@{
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