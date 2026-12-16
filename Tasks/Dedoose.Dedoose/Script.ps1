param($Context)

$ExportDedoose = Get-DumplingsTaskExport -From '#Dedoose.Dedoose' -Key 'Dedoose'

$Object1 = Invoke-WebRequest -Uri 'https://www.dedoose.com/download-the-app'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Installer') } catch {} }, 'First')[0].href
}

$Object2 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.Headers.'Content-Disposition'[0], '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportDedoose) -and $ExportDedoose.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportDedoose[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
