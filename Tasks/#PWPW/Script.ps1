$Prefix = 'https://sigillum.pl/pliki'
$Response = Invoke-WebRequest -Uri $Prefix
Publish-DumplingsTaskExport -Data ([ordered]@{
  PWPWDownloadPagePrefix = $Prefix
  PWPWDownloadPage = [ordered]@{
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