$Response = Invoke-WebRequest -Uri 'https://www.cpuid.com/softwares/cpu-z.html'
Publish-DumplingsTaskExport -Key 'CPUZDownloadPage' -Value ([ordered]@{
  Content = [string]$Response.Content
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