$Prefix = 'https://www.ichemlabs.com/download'
$Response = Invoke-WebRequest -Uri $Prefix
Publish-DumplingsTaskExport -Data ([ordered]@{
  iChemLabsPrefix = $Prefix
  iChemLabsApps = [ordered]@{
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