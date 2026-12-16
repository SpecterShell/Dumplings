$Prefix = 'https://www.benthicsoftware.com/downloads.html'
$Response = Invoke-WebRequest -Uri $Prefix
Publish-DumplingsTaskExport -Data ([ordered]@{
  BenthicSoftwarePrefix = $Prefix
  BenthicSoftwareApps = [ordered]@{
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