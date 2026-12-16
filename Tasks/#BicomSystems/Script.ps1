$Export_BicomSystemsDownloadRoot = 'https://downloads.bicomsystems.com/desktop/glocom/public/'
$Export_BicomSystemsChangelogRoot = 'https://www.bicomsystems.com/files/public/'

# The public site builds its picker with JavaScript, but the backing directory index is a plain fancyindex listing.
$Object1 = Invoke-WebRequest -Uri $Export_BicomSystemsDownloadRoot -UserAgent $DumplingsBrowserUserAgent

$Export_BicomSystemsVersions = $(foreach ($Link in $Object1.Links) {
    if ($Link.href -match '^(\d+(?:\.\d+)+)/$') {
      [pscustomobject]@{
        Version = [ChunkVersion]$Matches[1]
        Name    = $Matches[1]
      }
    }
  }) | Sort-Object -Property Version -Descending | ForEach-Object Name

Publish-DumplingsTaskExport -Data ([ordered]@{
  BicomSystemsDownloadRoot = $Export_BicomSystemsDownloadRoot
  BicomSystemsChangelogRoot = $Export_BicomSystemsChangelogRoot
  BicomSystemsVersions = $Export_BicomSystemsVersions
})