param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.xinshuru.com/xinshuru/data/updatelogs/pc.json'

# Version
$Context.CurrentState.Version = $Object1.winlogs[0].version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https:' + $Object1.wininfo.downloadurl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.winlogs[0].date | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.winlogs[0].features | ConvertTo-OrderedList | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
