# agtek.com serves a Cloudflare managed challenge to plain HTTP clients, so the page is
# fetched through the browser. Dependents query the download table through SelectSingleNode.
Import-DumplingsPlugin 'Browser.Playwright'
$Page = Invoke-PlaywrightFetch -Uri 'https://agtek.com/services-support/product-downloads/' -Headless -Stealth -SolveCloudflare

$AGTEKDownloadPageHtml = [string]$Page.Content
$AGTEKDownloadPage = $AGTEKDownloadPageHtml | ConvertFrom-Html
if (-not $AGTEKDownloadPage.SelectSingleNode('//td[@class="td-filename"]')) {
  throw 'The AGTEK download table is missing; the Cloudflare challenge was probably not solved.'
}

$AGTEKAppInstallerSource = Invoke-RestMethod -Uri 'https://agtek.s3.amazonaws.com/Agtek/EUkxrlekp0K4'
Publish-DumplingsTaskExport -Data ([ordered]@{
  AGTEKDownloadPage       = $AGTEKDownloadPageHtml
  AGTEKAppInstallerSource = $AGTEKAppInstallerSource
})