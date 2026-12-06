param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.kdocs.cn/kdg/api/v1/params/MusaConfig'

# Version
$Context.CurrentState.Version = $Object1.data.'download-url'.platforms.windows.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.'download-url'.platforms.windows.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.'download-url'.changeLog.更新点 | ConvertTo-UnorderedList | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Prefix = $Object1.data.'download-url'.hotUpdateUrl.win
    $Object2 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
