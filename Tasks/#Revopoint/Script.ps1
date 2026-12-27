Import-DumplingsPlugin 'Browser.Playwright'
$RevopointDownloadPageHtml = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.revopoint3d.com/pages/support-download'
  Read-PlaywrightPageContent -Page $Page
}
Publish-DumplingsTaskExport -Key 'RevopointDownloadPage' -Value ([string]$RevopointDownloadPageHtml)