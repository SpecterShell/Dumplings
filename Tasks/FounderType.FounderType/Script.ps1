param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://fclient.foundertype.com/version' -Method Post -Body @{
  browser_version = ''
  is_x86          = '0'
  mac             = ''
  platform        = 'fz_windows'
  source_type     = ''
  system          = ''
  tag             = '121'
  version         = ''
  secret          = $DumplingsSecret.FounderTypeSecret
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.founder_data.upgrade_url, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Object1.founder_data.upgrade_url "/fclient/pro/windows/$($Context.CurrentState.Version)/FounderClient_x86_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Object1.founder_data.upgrade_url "/fclient/pro/windows/$($Context.CurrentState.Version)/FounderClient_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.founder_data.content | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri (Join-Uri $Object1.founder_data.upgrade_url 'latest.yml') | ConvertFrom-Yaml

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
