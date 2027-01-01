param($Context)

$DownloadIndex = Invoke-WebRequest -Uri 'https://x3270.bgp.nu/download/'
$SeriesDirs = [regex]::Matches($DownloadIndex.Content, 'href="(\d{2}\.\d{2}/)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Descending

$LatestMatch = $null
foreach ($SeriesDir in $SeriesDirs) {
  $SeriesIndex = Invoke-WebRequest -Uri "https://x3270.bgp.nu/download/$SeriesDir"
  $InstallerMatches = [regex]::Matches($SeriesIndex.Content, 'href="(wc3270-(\d+\.\d+ga\d+)-setup\.exe)"')
  if ($InstallerMatches.Count -gt 0) {
    $LatestMatch = $InstallerMatches | Sort-Object { [int]($_.Groups[2].Value -replace '.*ga') } -Descending | Select-Object -First 1
    $LatestSeries = $SeriesDir
    break
  }
}

# Version
$Context.CurrentState.Version = $LatestMatch.Groups[2].Value

# Installer
$InstallerUrl = "https://x3270.bgp.nu/download/$LatestSeries$($LatestMatch.Groups[1].Value)"
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
