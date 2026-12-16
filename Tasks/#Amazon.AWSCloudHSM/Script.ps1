$AWSCloudHSMResponse = Invoke-WebRequest -Uri 'https://docs.aws.amazon.com/cloudhsm/latest/userguide/latest-releases.html'
Publish-DumplingsTaskExport -Data ([ordered]@{
  AWSCloudHSMDownloadPage       = [ordered]@{
    Links = @(
      foreach ($Link in @($AWSCloudHSMResponse.Links)) {
        [ordered]@{
          href      = [string]$Link.href
          innerText = [string]$Link.innerText
          outerHTML = [string]$Link.outerHTML
        }
      }
    )
  }
  AWSCloudHSMDownloadPageObject = [string]$AWSCloudHSMResponse.Content
})