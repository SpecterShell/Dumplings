param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.browser.yandex.com/update-info/browser/int/win-int.rss' -Body @{
  version = $Context.Status.Contains('New') ? '24.4.4.1168' : $Context.LastState.Version
  custo   = 'yes'
  manual  = 'yes'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.cdn.yandex.net/browser/int/$([regex]::Match($Object1.guid, '/(\d+_\d+_\d+_\d+_\d+)').Groups[1].Value)/en/Yandex.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.pubDate, 'ddd, dd MMM yyyy HH:mm:ss "UTC"', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
