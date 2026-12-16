param($Context)

$ExportASAPUtilitiesDownloadPage = Get-DumplingsTaskExport -From '#AMustInEveryOffice.ASAPUtilities' -Key 'ASAPUtilitiesDownloadPage'

# Installer
# User
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = $InstallerUserUrl = $ExportASAPUtilitiesDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('HS') -and $_.href.Contains('NoAdmin') } catch {} }, 'First')[0].href
}
$VersionUser = [regex]::Match($InstallerUserUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.')

# Machine
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'machine'
  InstallerUrl = $InstallerMachineUrl = $ExportASAPUtilitiesDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('HS') -and -not $_.href.Contains('NoAdmin') } catch {} }, 'First')[0].href
}
$VersionMachine = [regex]::Match($InstallerMachineUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.')

if ($VersionUser -ne $VersionMachine) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: user: ${VersionUser}, machine: ${VersionMachine}"
  return
}

# Version
$Context.CurrentState.Version = $VersionMachine

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = (Invoke-RestMethod -Uri 'https://www.asap-utilities.com/rss.php').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object3) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].description.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
