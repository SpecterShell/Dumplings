param($Context)

$Prefix = 'https://download.ej-technologies.com/jprofiler/'
$MajorVersion = [int]$Context.Config.WinGetIdentifier.Split('.')[2]
$SubmissionOptions = [ordered]@{}
if ((Invoke-WebRequest -Uri "${Prefix}updates${MajorVersion}.xml.nextAvailable" -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $SubmissionOptions['WinGetIdentifier'] = $Context.Config.WinGetIdentifier -replace $MajorVersion, (++$MajorVersion)
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Next major version ${MajorVersion} available"
}
$Object1 = (Invoke-RestMethod -Uri "${Prefix}updates${MajorVersion}.xml").updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '223' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl    = Join-Uri $Prefix $Object1.fileName
  InstallerSha256 = $Object1.sha256sum.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$Candidate = $TaskUpdate.CandidateState
if ($TaskUpdate.NeedsMetadata) {
  $null = Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Candidate.Version
    SourceVersion     = $Candidate.Version
    PackageLocale     = $Context.Config.Ice.Locale
  } -Lookup @{}
  if ('ReleaseNotesUrl' -in $Context.IceSnapshot.MissingFields) {
    $Candidate.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $null }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SubmissionOptions $SubmissionOptions -CurrentState $Candidate
