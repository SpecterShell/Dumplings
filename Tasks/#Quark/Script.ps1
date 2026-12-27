$QuarkAppsXml = Invoke-WebRequest -Uri 'https://qxpinfo.quark.com/Autoupdate/QuarkServer.xml' | Read-ResponseContent
Import-DumplingsPlugin 'Browser.Playwright'
$QuarkDownloadPage = Invoke-PlaywrightFetch -Uri 'https://www.quark.com/support/installers' -Headless -Stealth -WaitUntil NetworkIdle
Publish-DumplingsTaskExport -Data ([ordered]@{
  QuarkApps         = [string]$QuarkAppsXml
  QuarkDownloadPage = [ordered]@{
    Content = [string]$QuarkDownloadPage.Content
  }
})