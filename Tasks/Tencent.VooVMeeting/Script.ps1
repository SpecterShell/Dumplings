param($Context)

$ExportVooVMeeting1 = Get-DumplingsTaskExport -From '#Tencent.VooVMeeting#1' -Key 'VooVMeeting1'
$ExportVooVMeeting2 = Get-DumplingsTaskExport -From '#Tencent.VooVMeeting#2' -Key 'VooVMeeting2'

# Download
$Version1 = @($ExportVooVMeeting1.Keys)[-1] ?? '0'
# Upgrade
$Version2 = @($ExportVooVMeeting2.Keys)[-1] ?? '0'

if ([ChunkVersion]$Version1 -ge [ChunkVersion]$Version2) {
  # Version
  $Context.CurrentState.Version = $Version = $Version1

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $ExportVooVMeeting1.$Version1.InstallerUrl
  }
  # $Context.CurrentState.Installer += [ordered]@{
  #   Architecture = 'x64'
  #   InstallerUrl = $ExportVooVMeeting1.$Version1.InstallerUrlX64
  # }
} else {
  # Version
  $Context.CurrentState.Version = $Version = $Version2

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $ExportVooVMeeting2.$Version2.InstallerUrl
  }
  # $Context.CurrentState.Installer += [ordered]@{
  #   Architecture = 'x64'
  #   InstallerUrl = $ExportVooVMeeting2.$Version2.InstallerUrlX64
  # }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($ExportVooVMeeting1.Contains($Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportVooVMeeting1.$Version.ReleaseTime
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    if ($ExportVooVMeeting2.Contains($Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportVooVMeeting2.$Version.ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
