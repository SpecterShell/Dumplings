param($Context)

$ExportPowerAutomateDesktop = Get-DumplingsTaskExport -From '#Microsoft.PowerAutomateDesktop' -Key 'PowerAutomateDesktop'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    if (($null -ne $ExportPowerAutomateDesktop) -and $ExportPowerAutomateDesktop.Contains($CandidateState.Version -replace '(?<=^|\.)0+')) {
      # ReleaseTime
      $CandidateState.ReleaseTime = $ExportPowerAutomateDesktop[$CandidateState.Version -replace '(?<=^|\.)0+'].ReleaseTime | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://go.microsoft.com/fwlink/?linkid=2102613'
  # InstallerUrl = Get-RedirectedUrl -Uri 'https://go.microsoft.com/fwlink/?linkid=2164365'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
