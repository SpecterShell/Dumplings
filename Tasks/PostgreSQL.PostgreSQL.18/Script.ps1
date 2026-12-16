param($Context)

$ExportPostgreSQLDownloadPage = Get-DumplingsTaskExport -From '#PostgreSQL.PostgreSQL' -Key 'PostgreSQLDownloadPage' | ConvertFrom-Html

$Object1 = $ExportPostgreSQLDownloadPage

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = Get-RedirectedUrl -Uri $Object1.SelectSingleNode('//table/tbody/tr[starts-with(./td[1]/text(), "18")][1]/td[5]/a').Attributes['href'].Value
}

# Version
$VersionMatches = [regex]::Match($InstallerUrl, '((18(\.\d+)+)-\d+)')
$Context.CurrentState.Version = $VersionMatches.Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://www.postgresql.org/docs/release/$($VersionMatches.Groups[2].Value)/"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
