param($Context)

$ExportMubu = Get-DumplingsTaskExport -From '#Shilihu.Mubu' -Key 'Mubu'

$Object1 = Invoke-RestMethod -Uri 'https://api2.mubu.com/v3/api/desktop_client/latest_version'

# Version
$Context.CurrentState.Version = $Object1.data.windows

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://assets.mubu.com/client/$($Context.CurrentState.Version)/win/Mubu-$($Context.CurrentState.Version)-ia32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://assets.mubu.com/client/$($Context.CurrentState.Version)/win/Mubu-$($Context.CurrentState.Version)-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportMubu) -and $ExportMubu.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportMubu[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
