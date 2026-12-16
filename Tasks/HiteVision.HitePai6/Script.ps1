param($Context)

$ExportHiteVisionApps = Get-DumplingsTaskExport -From '#HiteVision' -Key 'HiteVisionApps'
$ExportHitePai6 = Get-DumplingsTaskExport -From '#HiteVision.HitePai6' -Key 'HitePai6'

$Object1 = $ExportHiteVisionApps['6AD336C7-7204-444D-BAE6-B1010B13888B']

# Version
$Context.CurrentState.Version = $Object1.appVersion -replace '^V'

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.packageDownloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.createTime | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

    if (($null -ne $ExportHitePai6) -and $ExportHitePai6.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportHitePai6[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
