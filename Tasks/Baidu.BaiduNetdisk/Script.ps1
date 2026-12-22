param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://pan.baidu.com/disk/cmsdata?do=client').guanjia

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.version, '(\d+\.\d+\.\d+\.\d+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Object1.version, '(\d+\.\d+\.\d+)\.\d+').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Query         = [ordered]@{ Architecture = 'x86' }
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.url_2
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.publish | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://pan.baidu.com/disk/cmsdata?platform=guanjia').list | Where-Object -FilterScript { $_.version -eq $Object1.version } | Select-Object -First 1
    if ($Object2.detail) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object2.detail | ForEach-Object -Process { @($_.title) + $_.more } | Format-Text | ConvertTo-OrderedList
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
