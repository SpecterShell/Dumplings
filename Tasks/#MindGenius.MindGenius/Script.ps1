# The /checkversion/ endpoint is gone (HTTP 404); the download page carries the same
# versionless edge.mindgenius.com installers that the dependent tasks select.
$Response = Invoke-WebRequest -Uri 'https://www.mindgenius.com/download/' -UserAgent $DumplingsBrowserUserAgent
Publish-DumplingsTaskExport -Key 'MindGeniusDownloadPage' -Value ([ordered]@{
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