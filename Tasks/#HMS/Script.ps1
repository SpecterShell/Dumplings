$Response = Invoke-WebRequest -Uri 'https://www.hms-networks.com/support/general-downloads'
Publish-DumplingsTaskExport -Key 'HMSDownloadPage' -Value ([ordered]@{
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