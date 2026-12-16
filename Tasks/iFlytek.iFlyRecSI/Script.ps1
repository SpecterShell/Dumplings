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
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportiFlyRecSI1) -and $ExportiFlyRecSI1.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportiFlyRecSI1[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    if (($null -ne $ExportiFlyRecSI2) -and $ExportiFlyRecSI2.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportiFlyRecSI2[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -ForceSubmit:($TaskUpdate.ShouldMessage -and -not $TaskUpdate.ShouldSubmit)
