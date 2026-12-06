param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://delta.dev/api/releases/stable/latest/asset?asset=delta&os=windows&arch=x86_64'
$Object2 = Invoke-RestMethod -Uri 'https://delta.dev/api/releases/stable/latest/asset?asset=delta&os=windows&arch=aarch64'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'burn'
  InstallerUrl  = $Object1.url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'burn'
  InstallerUrl  = $Object2.url | ConvertTo-UnescapedUri
}

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object1.version), arm64: $($Object2.version)"
  return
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
