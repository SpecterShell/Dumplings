param($Context)

$ExportWeMeetOutlookPlugin1 = Get-DumplingsTaskExport -From '#Tencent.WeMeetOutlookPlugin#1' -Key 'WeMeetOutlookPlugin1'
$ExportWeMeetOutlookPlugin2 = Get-DumplingsTaskExport -From '#Tencent.WeMeetOutlookPlugin#2' -Key 'WeMeetOutlookPlugin2'

# Download
$Version1 = @($ExportWeMeetOutlookPlugin1.Keys)[-1] ?? '0'
# Upgrade
$Version2 = @($ExportWeMeetOutlookPlugin2.Keys)[-1] ?? '0'

if ([ChunkVersion]$Version1 -ge [ChunkVersion]$Version2) {
  # Version
  $Context.CurrentState.Version = $Version = $Version1

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = $ExportWeMeetOutlookPlugin1.$Version1.InstallerUrl
  }
} else {
  # Version
  $Context.CurrentState.Version = $Version = $Version2

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = $ExportWeMeetOutlookPlugin2.$Version2.InstallerUrl
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($ExportWeMeetOutlookPlugin1.Contains($Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportWeMeetOutlookPlugin1.$Version.ReleaseTime
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    if ($ExportWeMeetOutlookPlugin2.Contains($Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportWeMeetOutlookPlugin2.$Version.ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
