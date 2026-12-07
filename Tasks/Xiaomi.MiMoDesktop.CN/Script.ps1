param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mimocode-cdn.xiaomimimo.com/mimocode/mimodesktop/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.platforms.'win-x64'.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.platforms.'win-x64'.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.platforms.'win-x64'.notes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri (Join-Uri $Object1.platforms.'win-x64'.winFeedUrl 'latest.yml') | ConvertFrom-Yaml

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
