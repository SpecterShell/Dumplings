$Response = Invoke-WebRequest -Uri 'https://www.asap-utilities.com/download.php'
Publish-DumplingsTaskExport -Key 'ASAPUtilitiesDownloadPage' -Value ([ordered]@{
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