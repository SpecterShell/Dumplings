param($Context)

$ExportiFlyRecSI1 = Get-DumplingsTaskExport -From '#iFlytek.iFlyRecSI#1' -Key 'iFlyRecSI1'
$ExportiFlyRecSI2 = Get-DumplingsTaskExport -From '#iFlytek.iFlyRecSI#2' -Key 'iFlyRecSI2'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = Get-RedirectedUrl -Uri 'https://tongchuan.iflyrec.com/download/tjhz/windows/TJTC001'
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '_(\d+\.\d+\.\d+)[_.]').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      if (($null -ne $ExportiFlyRecSI1) -and $ExportiFlyRecSI1.Contains($Context.CurrentState.Version)) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $ExportiFlyRecSI1[$Context.CurrentState.Version].ReleaseTime | Get-Date -AsUTC
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
      }

      if (($null -ne $ExportiFlyRecSI2) -and $ExportiFlyRecSI2.Contains($Context.CurrentState.Version)) {
        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ExportiFlyRecSI2[$Context.CurrentState.Version].ReleaseNotesCN
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
