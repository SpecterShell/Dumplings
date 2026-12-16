param($Context)

$ExportTencentMeeting1 = Get-DumplingsTaskExport -From '#Tencent.TencentMeeting#1' -Key 'TencentMeeting1'
$ExportTencentMeeting2 = Get-DumplingsTaskExport -From '#Tencent.TencentMeeting#2' -Key 'TencentMeeting2'

# Download
$Version1 = @($ExportTencentMeeting1.Keys)[-1] ?? '0'
# Upgrade
$Version2 = @($ExportTencentMeeting2.Keys)[-1] ?? '0'

if ([ChunkVersion]$Version1 -ge [ChunkVersion]$Version2) {
  # Version
  $Context.CurrentState.Version = $Version = $Version1

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $ExportTencentMeeting1.$Version1.InstallerUrl
  }
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $ExportTencentMeeting1.$Version1.InstallerUrlX64
  }
} else {
  # Version
  $Context.CurrentState.Version = $Version = $Version2

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $ExportTencentMeeting2.$Version2.InstallerUrl
  }
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $ExportTencentMeeting2.$Version2.InstallerUrlX64
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($ExportTencentMeeting1.Contains($Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportTencentMeeting1.$Version.ReleaseTime
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    if ($ExportTencentMeeting2.Contains($Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportTencentMeeting2.$Version.ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
