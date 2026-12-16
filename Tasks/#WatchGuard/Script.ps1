$Response = Invoke-WebRequest -Uri 'https://software.watchguard.com/SoftwareDownloads?current=true&familyId=a2R6S00000535EzUAI'
Publish-DumplingsTaskExport -Key 'WatchGuardDownloadPage' -Value ([ordered]@{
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