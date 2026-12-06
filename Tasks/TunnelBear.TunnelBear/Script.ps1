param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    if ($Global:DumplingsStorage.Contains('TunnelBear') -and $Global:DumplingsStorage['TunnelBear'].Contains($CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage['TunnelBear'][$CandidateState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://tunnelbear.s3.amazonaws.com/downloads/pc/TunnelBear-Installer.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
