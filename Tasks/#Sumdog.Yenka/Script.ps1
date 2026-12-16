$Response = Invoke-WebRequest -Uri 'https://yenka.com/yenka-home-installers/'
Publish-DumplingsTaskExport -Key 'YenkaDownloadPage' -Value ([ordered]@{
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