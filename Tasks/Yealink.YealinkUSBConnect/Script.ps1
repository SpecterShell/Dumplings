param($Context)

$ExportYealinkUSBConnect = Get-DumplingsTaskExport -From '#Yealink.YealinkUSBConnect' -Key 'YealinkUSBConnect'

$Object1 = Invoke-WebRequest -Uri 'https://www.yealink.com/en/product-detail/usb-connect-management'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+\.\d+\.\d+\.\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportYealinkUSBConnect) -and $ExportYealinkUSBConnect.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportYealinkUSBConnect[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -AsUTC
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportYealinkUSBConnect[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportYealinkUSBConnect[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseTime (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
