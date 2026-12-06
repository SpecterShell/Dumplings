param($Context)

$Prefix = 'https://pkgs.tailscale.com/stable/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}?mode=json&os=windows"

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = Join-Uri $Prefix "tailscale-setup-full-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri $Prefix $Object1.Installer.'x86.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri $Prefix $Object1.Installer.'amd64.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri $Prefix $Object1.Installer.'arm64.msi'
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
    # Do not inherit a link to the previous release while this one is pending.
    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate
