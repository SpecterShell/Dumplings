$Prefix = 'https://www.xploview.com/'
$Response = Invoke-WebRequest -Uri $Prefix
Publish-DumplingsTaskExport -Data ([ordered]@{
  xploviewPrefix = $Prefix
  xploviewDownloadPage = [ordered]@{
    Links = @(
      foreach ($Link in @($Response.Links)) {
        [ordered]@{
          href      = [string]$Link.href
          innerText = [string]$Link.innerText
          outerHTML = [string]$Link.outerHTML
        }
      }
    )
  }
})