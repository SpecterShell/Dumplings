param($Context)

$Prefix = 'https://ftpmirror.gnu.org/octave/windows/'

$Object1 = Invoke-WebRequest -Uri 'https://ftp.gnu.org/gnu/octave/windows/?C=N;O=D;V=1;F=0;P=*-w64-installer.exe' | ConvertFrom-Html

$InstallerName = $Object1.SelectSingleNode('/html/body/ul/li[2]/a').Attributes['href'].Value

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerName, '(\d+\.\d+\.\d+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Prefix + $InstallerName
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = $Prefix + $InstallerName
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
