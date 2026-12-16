$Response = Invoke-WebRequest -Uri 'https://download.invantive.com/'
Publish-DumplingsTaskExport -Key 'InvantiveDownloadPage' -Value ([ordered]@{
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