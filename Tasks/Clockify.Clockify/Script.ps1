param($Context)

$ExportClockify = Get-DumplingsTaskExport -From '#Clockify.Clockify' -Key 'Clockify'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    if (($null -ne $ExportClockify) -and $ExportClockify.Contains($CandidateState.Version)) {
      # ReleaseTime
      $CandidateState.ReleaseTime = $ExportClockify[$CandidateState.Version].ReleaseTime | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportClockify[$CandidateState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://clockify.me/downloads/clockify-setup.msi'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
