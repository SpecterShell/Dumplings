param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.rsiguard.com/cgi-bin/update.php' -Body @{
  vers     = $Context.Status.Contains('New') ? 'v6.2.16.0' : "v$($Context.LastState.Version)"
  cc       = '0'
  mfc      = '1'
  platform = 'win'
} | Split-LineEndings

# Version
$Context.CurrentState.Version = $Object1[1].Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1[2].Trim() | Split-Uri -LeftPart 'Path'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
