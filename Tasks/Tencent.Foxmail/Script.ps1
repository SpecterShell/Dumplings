param($Context)

$ExportFoxmail = Get-DumplingsTaskExport -From '#Tencent.Foxmail' -Key 'Foxmail'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.foxmail.com/win/download'
}

# Version
$Context.CurrentState.Version = [regex]::Match((Get-RedirectedUrl -Uri 'https://www.foxmail.com/win/download'), '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportFoxmail) -and $ExportFoxmail.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportFoxmail[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
