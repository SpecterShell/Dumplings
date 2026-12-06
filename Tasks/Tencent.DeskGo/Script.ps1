param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://s.pcmgr.qq.com/tapi/web/searchcgi.php?type=search&keyword=腾讯桌面整理').list.Where({ $_.SoftID -eq 23125 }, 'First')[0].xmlInfo | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.soft.versionname

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.soft.url.'#cdata-section' -replace 'sw\.pcmgr\.qq\.com/.+?/.+?/', 'webcdn.m.qq.com/'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.soft.publishdate | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.soft.whatsnew.'#cdata-section' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
