param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = Get-RedirectedUrl -Uri 'https://download.iflynote.com/voicenote_pc_win'
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '-(\d+\.\d+\.\d+)[-.]').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage.Contains('iFlyNote1') -and $Global:DumplingsStorage.iFlyNote1.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage.iFlyNote1[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }

    if ($Global:DumplingsStorage.Contains('iFlyNote2') -and $Global:DumplingsStorage.iFlyNote2.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Global:DumplingsStorage.iFlyNote2[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
