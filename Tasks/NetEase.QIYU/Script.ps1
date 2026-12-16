param($Context)

$ExportQIYU = Get-DumplingsTaskExport -From '#NetEase.QIYU' -Key 'QIYU'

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
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.result.pcWorkstation.updateTime | Get-Date -Format 'yyyy-MM-dd'

    if (($null -ne $ExportQIYU) -and $ExportQIYU.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportQIYU[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
