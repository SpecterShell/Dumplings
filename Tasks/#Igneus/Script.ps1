$Prefix = 'https://www.igneusinc.com/download.html'
$Response = Invoke-WebRequest -Uri $Prefix
Publish-DumplingsTaskExport -Data ([ordered]@{
  IgneusPrefix = $Prefix
  IgneusDownloadPage = [ordered]@{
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