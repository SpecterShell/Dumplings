param($Context)

$Prefix = 'https://download.kde.org/stable/haruna/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$Prefix += ($Object1.Links.Where({ try { $_.href -match '^(\d+(?:\.\d+)+)/$' } catch {} }).href | Sort-Object -Property { [ChunkVersion]([regex]::Match($_, '^(\d+(?:\.\d+)+)/$').Groups[1].Value) } -Bottom 1)

$Object2 = Invoke-WebRequest -Uri $Prefix

$InstallerName = $Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86_64') } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerName, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $InstallerName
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate
