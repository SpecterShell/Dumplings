# The site serves a Cloudflare managed challenge to plain HTTP clients, so the page is
# fetched through the browser. Dependents select installers from the extracted links.
Import-DumplingsPlugin 'Browser.Playwright'
$Page = Invoke-PlaywrightFetch -Uri 'https://www.visionaid.co.uk/visionaid-international---voice-downloads' -Headless -Stealth -SolveCloudflare
$Links = $Page.Content | Get-EmbeddedLinks
if (-not $Links) {
  throw 'The VisionAid download page exposed no links; the Cloudflare challenge was probably not solved.'
}
$Installers = @($Links).Where({ $_.href -and ($_.href -match 'Ivona' -or $_.href -match 'Vocalizer') })
if (-not $Installers) {
  throw 'The VisionAid download page exposed no voice-pack installers; the Cloudflare challenge was probably only partially solved.'
}

$Export_VisionAidDownloadPage = $Links
Publish-DumplingsTaskExport -Key 'VisionAidDownloadPage' -Value $Export_VisionAidDownloadPage