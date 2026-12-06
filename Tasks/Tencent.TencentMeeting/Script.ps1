param($Context)

# Download
$Version1 = @($Global:DumplingsStorage['TencentMeeting1'].Keys)[-1] ?? '0'
# Upgrade
$Version2 = @($Global:DumplingsStorage['TencentMeeting2'].Keys)[-1] ?? '0'

if ([ChunkVersion]$Version1 -ge [ChunkVersion]$Version2) {
  # Version
  $Context.CurrentState.Version = $Version = $Version1

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $Global:DumplingsStorage['TencentMeeting1'].$Version1.InstallerUrl
  }
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $Global:DumplingsStorage['TencentMeeting1'].$Version1.InstallerUrlX64
  }
} else {
  # Version
  $Context.CurrentState.Version = $Version = $Version2

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x86'
    InstallerUrl = $Global:DumplingsStorage['TencentMeeting2'].$Version2.InstallerUrl
  }
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $Global:DumplingsStorage['TencentMeeting2'].$Version2.InstallerUrlX64
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage['TencentMeeting1'].Contains($Version)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Global:DumplingsStorage['TencentMeeting1'].$Version.ReleaseTime
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }

    if ($Global:DumplingsStorage['TencentMeeting2'].Contains($Version)) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage['TencentMeeting2'].$Version.ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
