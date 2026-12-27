# The site serves a Cloudflare managed challenge to plain HTTP clients, so the page is
# fetched through the browser. Dependents select installers from the extracted links.
$Export_DMTDownloadPageUrl = 'https://www.dmt.dk/software-downloads.html'

Import-DumplingsPlugin 'Browser.Playwright'
$Page = Invoke-PlaywrightFetch -Uri $Export_DMTDownloadPageUrl -Headless -Stealth -SolveCloudflare
$Links = $Page.Content | Get-EmbeddedLinks
if (-not $Links) {
  throw 'The DMT download page exposed no links; the Cloudflare challenge was probably not solved.'
}

$Export_DMTDownloadPage = $Links

Publish-DumplingsTaskExport -Data ([ordered]@{
  DMTDownloadPageUrl = $Export_DMTDownloadPageUrl
  DMTDownloadPage = $Export_DMTDownloadPage
})