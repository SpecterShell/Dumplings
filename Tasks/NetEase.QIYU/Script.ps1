param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://qiyukf.com/download/getDownloadInfoV2?type=pcWorkstation'

# Version
$Context.CurrentState.Version = $Object1.result.pcWorkstation.version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  # InstallerUrl = $Object1.result.pcWorkstation.app
  InstallerUrl = "https://ysf.qiyukf.net/QIYU_PC_Setup_$($Object1.result.pcWorkstation.version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.result.pcWorkstation.updateTime | Get-Date -Format 'yyyy-MM-dd'

    if ($Global:DumplingsStorage.Contains('QIYU') -and $Global:DumplingsStorage.QIYU.Contains($Context.CurrentState.Version)) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage.QIYU[$Context.CurrentState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
