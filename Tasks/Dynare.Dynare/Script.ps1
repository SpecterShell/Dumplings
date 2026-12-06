param($Context)

$Prefix = 'https://www.dynare.org/release/windows/'
$Object1 = Invoke-WebRequest -Uri $Prefix

$InstallerUrl = Join-Uri $Prefix ($Object1.Links.Where({ try { $_.href -match '^dynare-(\d+(?:\.\d+)+)-win\.exe$' } catch {} }).href | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1)

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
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
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate
